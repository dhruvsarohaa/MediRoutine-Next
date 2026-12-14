import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/dates.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/family_member.dart';
import '../../models/scheduled_dose.dart';
import '../../store/app_store.dart';
import '../../store/signatures.dart';
import '../family/family_photo.dart';
import '../notifications/refill_inventory_sheet.dart';
import 'add_medicine_sheet.dart';
import 'dose_row_card.dart';

/// Schedule tab, ported from `MedicineScheduleView` (Views/MedicineScheduleView.swift).
/// Number of times the screen's `build` ran; tests use it to prove unrelated store changes do not rebuild it.
@visibleForTesting
int debugScheduleBuilds = 0;

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key, this.initialView});

  final ScheduleViewRequest? initialView;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  static const weekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ]; // :9

  int _daysAhead = 0;
  final _newDoseRow = GlobalKey();
  String? _newDoseId;
  late String? _selectedMember = widget.initialView?.memberId;
  late final _search = TextEditingController(text: widget.initialView?.query);

  Palette get _p => Palette.of(context);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matchesSearch(ScheduledDose dose) {
    final query = _search.text.toLowerCase();
    return query.isEmpty ||
        dose.medicineName.toLowerCase().contains(query) ||
        medicineText(
          context,
          dose.medicineName,
        ).toLowerCase().contains(query) ||
        dose.doseDescription.toLowerCase().contains(query);
  }

  /// `filteredSchedule` (:21-29).
  List<ScheduledDose> _filtered(AppStore store, List<ScheduledDose> doses) =>
      doses.where((dose) {
        final member = _selectedMember;
        return (member == null || store.doseBelongsTo(dose, member)) &&
            _matchesSearch(dose);
      }).toList();

  Future<void> _addMedicine(AppStore store) async {
    final dose = await showAddMedicineSheet(
      context,
      initialMember: store.familyMembers
          .where((member) => member.id == _selectedMember)
          .firstOrNull,
    );
    if (dose == null || !mounted) return;

    final today = store.now;
    var firstDay = 0;
    while (firstDay < weekdays.length &&
        !dose.recurrence.includes(addCalendarDays(today, firstDay))) {
      firstDay++;
    }
    setState(() {
      _daysAhead = firstDay;
      if (!_matchesSearch(dose)) _search.clear();
      final member = _selectedMember;
      if (member != null && !store.doseBelongsTo(dose, member)) {
        _selectedMember = null;
      }
      _newDoseId = dose.id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final rowContext = _newDoseRow.currentContext;
      if (rowContext != null) {
        Scrollable.ensureVisible(rowContext, alignment: 0.35);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppStore, int>((s) => s.scheduleScreenSignature);
    final store = context.read<AppStore>();
    debugScheduleBuilds++;
    final today = store.now;
    final date = addCalendarDays(today, _daysAhead);
    final doses = store.scheduleForDay(date);
    final filtered = _filtered(store, doses);

    return Scaffold(
      backgroundColor: _p.screen,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(store),
              const SizedBox(height: 20),
              _searchBar(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: PillButton(
                    key: const Key('schedule-refill-stock'),
                    label: 'Refill Medicine Stock',
                    icon: Icons.inventory_2_outlined,
                    foreground: _p.text,
                    background: _p.card,
                    onTap: () => showIosSheet(
                      context,
                      (_) => const RefillInventorySheet(),
                    ),
                  ),
                ),
              ),
              _dayChips(today),
              const SizedBox(height: 20),
              _memberChips(store),
              const SizedBox(height: 24),
              _dateRow(date, filtered.length),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: filtered.isEmpty
                    ? _EmptyState(hasDoses: doses.isNotEmpty)
                    : Column(
                        children: [
                          for (final (i, dose) in filtered.indexed) ...[
                            if (i > 0) const SizedBox(height: 14),
                            DoseRowCard(
                              key: dose.id == _newDoseId
                                  ? _newDoseRow
                                  : ValueKey(dose.id),
                              dose: dose,
                              medicine: store.medicineById(dose.medicineId),
                              onToggle: _daysAhead == 0
                                  ? () => store.toggleDoseTaken(dose.id)
                                  : null,
                              onRefill: () => store.refillMedicine(
                                dose.medicineId,
                                amount: 30,
                              ),
                              onDelete: () =>
                                  store.deleteMedicine(dose.medicineId),
                            ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 20),
              _ReminderPromoCard(
                title: store.tr('Set custom reminder for any medicine.'),
              ),
              const SizedBox(height: 24),
              _addMedicineButton(store),
              const SizedBox(height: 24), // space after the final action
            ],
          ),
        ),
      ),
    );
  }

  // MARK: Header (:35-95)
  Widget _header(AppStore store) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(
                  store.tr('Medicine Schedule'),
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: _p.text,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 4),
                UiText(
                  store.tr('Never miss a dose'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: _p.secondary,
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: _PillButton(
              icon: Icons.notification_add,
              label: 'Test Push',
              color: AppColors.cyberCyan,
              fontSize: 12,
              horizontal: 9,
              onTap: () {
                Haptics.medium();
                store.fireTestReminder();
              },
            ),
          ),
          if (_daysAhead == 0) ...[
            const SizedBox(width: 8),
            Flexible(
              child: _PillButton(
                icon: Icons.check_circle,
                label: 'Take All',
                color: AppColors.neonGreen,
                fontSize: 13,
                horizontal: 12,
                onTap: store.markAllDosesTaken,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // MARK: Search (:98-124)
  Widget _searchBar() {
    final active = _search.text.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        decoration: BoxDecoration(
          color: _p.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: active ? _p.accent : _p.line),
        ),
        child: Row(
          children: [
            Icon(Icons.search, size: 20, color: _p.secondary),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const Key('schedule-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: _p.text,
                ),
                decoration: InputDecoration(
                  hintText: uiCopy(
                    context,
                    'Search medicine, dosage or condition...',
                  ),
                  hintStyle: TextStyle(color: _p.secondary),
                  filled: false,
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            if (active)
              GestureDetector(
                onTap: () => setState(_search.clear),
                child: Icon(Icons.cancel, color: _p.secondary, size: 18),
              ),
          ],
        ),
      ),
    );
  }

  // MARK: Day selector (:127-154)
  Widget _dayChips(DateTime today) {
    final days = [
      'Today',
      for (var offset = 1; offset <= weekdays.length; offset++)
        weekdays[addCalendarDays(today, offset).weekday - 1],
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < days.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            GestureDetector(
              key: Key('day-chip-${days[i]}'),
              onTap: () {
                setState(() => _daysAhead = i);
                Haptics.light();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _daysAhead == i ? AppColors.primaryRed : _p.card,
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: _daysAhead == i
                        ? Colors.transparent
                        : _p.secondary.withValues(alpha: 0.15),
                  ),
                ),
                child: UiText(
                  days[i],
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _daysAhead == i ? Colors.white : _p.text,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // MARK: Family member filter (:157-187)
  Widget _memberChips(AppStore store) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          _memberChip('All'),
          for (final member in store.familyMembers) ...[
            const SizedBox(width: 8),
            _memberChip(store.memberPickerLabel(member), profile: member),
          ],
        ],
      ),
    );
  }

  Widget _memberChip(String member, {FamilyMember? profile}) {
    final id = profile?.id;
    final selected = _selectedMember == id;
    final fg = selected ? AppColors.cyberCyan : _p.secondary;
    return GestureDetector(
      key: Key(
        'member-chip-${id == null || member == profile?.name ? member : id}',
      ),
      onTap: () {
        setState(() => _selectedMember = id);
        Haptics.light();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.cyberCyan.withValues(alpha: 0.2)
              : _p.secondary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: selected ? AppColors.cyberCyan : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (id != null) ...[
              FamilyPhoto(
                member: profile,
                size: 28,
                zoom: false,
                fallback: Icon(
                  Icons.account_circle_outlined,
                  size: 14,
                  color: fg,
                ),
              ),
              const SizedBox(width: 5),
            ],
            UiText(
              member,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // MARK: Selected date row (:190-206)
  Widget _dateRow(DateTime date, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          const Icon(
            Icons.edit_calendar,
            size: 18,
            color: AppColors.primaryRed,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: UiText(
              DateFormat('EEE, d MMM yyyy', uiDateLocale(context)).format(date),
              key: const Key('schedule-date'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: _p.text,
              ),
            ),
          ),
          UiText(
            '$count scheduled',
            style: mono(12, FontWeight.bold, _p.secondary),
          ),
        ],
      ),
    );
  }

  // MARK: "+ Add Medicine" (:269-288)
  Widget _addMedicineButton(AppStore store) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: GestureDetector(
        key: const Key('schedule-add-medicine'),
        onTap: () => _addMedicine(store),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.primaryRed,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add_circle, size: 22, color: Colors.white),
              const SizedBox(width: 10),
              UiText(
                store.tr('+ Add Medicine'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.fontSize,
    required this.horizontal,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final double fontSize;
  final double horizontal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(100),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: fontSize + 2, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: UiText(
                label,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// MARK: Empty state (:210-219)
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.hasDoses});

  final bool hasDoses;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          Icon(
            Icons.medication_outlined,
            size: 40,
            color: p.secondary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 12),
          UiText(
            hasDoses
                ? 'No medications match your filter.'
                : 'No scheduled medicines yet.',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: p.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

// MARK: Custom reminder promo card (:234-266)
class _ReminderPromoCard extends StatelessWidget {
  const _ReminderPromoCard({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.promo,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFFBBF24).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 24,
            backgroundColor: Color(0xFFFEF3C7),
            child: Icon(
              Icons.notification_important,
              size: 24,
              color: Color(0xFFD97706),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 3),
                UiText(
                  'Add custom timing, refill alerts and stock warnings',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: p.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
