import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/medicine_form_icon.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/dose_recurrence.dart';
import '../../models/family_member.dart';
import '../../models/medicine.dart';
import '../../models/scheduled_dose.dart';
import '../../store/app_store.dart';

/// Opens the Add Medicine sheet (`store.showingAddMedicineSheet = true` in Swift).
Future<ScheduledDose?> showAddMedicineSheet(
  BuildContext context, {
  FamilyMember? initialMember,
}) {
  return showIosSheet<ScheduledDose>(
    context,
    (_) => AddMedicineSheet(initialMember: initialMember),
  );
}

/// Ported from `AddMedicineView` (Views/AddMedicineView.swift).
class AddMedicineSheet extends StatefulWidget {
  const AddMedicineSheet({super.key, this.initialMember});

  final FamilyMember? initialMember;

  @override
  State<AddMedicineSheet> createState() => _AddMedicineSheetState();
}

class _AddMedicineSheetState extends State<AddMedicineSheet> {
  static const popularMedicines = [
    'Paracetamol',
    'Vitamin D3',
    'Atorvastatin',
    'Metformin',
    'Amoxicillin',
    'Cetirizine',
    'Omeprazole',
    'Ibuprofen',
  ]; // :16-18
  static const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const dosageOptions = [
    '250 mg',
    '500 mg',
    '650 mg',
    '1000 IU',
    '5 mg',
    '10 mg',
    '20 mg',
    '50 mg',
    '5 ml',
  ]; // :21

  final _name = TextEditingController();
  String _dosage = '500 mg';
  int _quantity = 1;
  MedicineForm _form = MedicineForm.tablet;
  MealTiming _timing = MealTiming.afterFood;
  late DateTime _time = context.read<AppStore>().now;

  DoseRepeat _repeat = DoseRepeat.daily;
  late int _weeklyDay = _time.weekday;
  final _specificDays = <int>{};
  late FamilyMember? _member =
      widget.initialMember ?? context.read<AppStore>().thisPhoneProfile;

  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      (_repeat != DoseRepeat.specificDays || _specificDays.isNotEmpty);

  Palette get _p => Palette.of(context);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (!_canSave) return;
    final store = context.read<AppStore>();
    final dose = store.addMedicine(
      name: _name.text.trim(),
      dosage: _dosage,
      form: _form,
      quantity: _quantity,
      timing: _timing,
      time: _time,
      memberName: _member?.name ?? store.userName,
      memberId: _member?.id,
      repeat: _repeat,
      weekdays: switch (_repeat) {
        DoseRepeat.weekly => [_weeklyDay],
        DoseRepeat.specificDays => _specificDays,
        _ => const [],
      },
    );
    Navigator.of(context).pop(dose);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_time),
    );
    if (picked != null) {
      setState(
        () => _time = DateTime(
          _time.year,
          _time.month,
          _time.day,
          picked.hour,
          picked.minute,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = _p;
    return IosSheetScaffold(
      title: store.tr('Add Medicine'),
      leading: SheetPillButton(
        label: 'Cancel',
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 30),
        children: [
          // Header pill (:32-42)
          _Padded(
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 10,
                  backgroundColor: AppColors.primaryRed,
                  child: MedicineFormIcon(
                    form: MedicineForm.tablet,
                    color: Colors.white,
                    size: 12,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: UiText(
                    'Quick & Easy Medicine Setup',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: p.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Medicine name + popular chips (:45-92)
          _Section(
            label: 'Medicine Name',
            children: [
              _FieldBox(
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('add-med-name'),
                        controller: _name,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: p.text,
                        ),
                        decoration: InputDecoration(
                          hintText: uiCopy(context, 'e.g. Paracetamol'),
                          hintStyle: TextStyle(
                            color: p.secondary.withValues(alpha: 0.5),
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    Icon(Icons.search, color: p.secondary),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    for (final med in popularMedicines) ...[
                      _Chip(
                        key: Key('popular-$med'),
                        label: medicineText(context, med),
                        selected: _name.text == med,
                        onTap: () {
                          setState(() => _name.text = med);
                          Haptics.light();
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Dosage menu + quantity stepper (:95-134)
          _Section(
            label: 'Dosage & Quantity',
            children: [
              Row(
                children: [
                  Expanded(
                    child: _MenuField<String>(
                      key: const Key('add-med-dosage'),
                      value: _dosage,
                      options: dosageOptions,
                      labelOf: (v) => v,
                      fontSize: 17,
                      fontWeight: FontWeight.w400,
                      chevronSize: 14,
                      onSelected: (v) => setState(() => _dosage = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _FieldBox(
                      child: Row(
                        children: [
                          Expanded(
                            child: UiText(
                              '$_quantity ${_form.value}',
                              key: const Key('add-med-quantity'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 17, color: p.text),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _Stepper(
                            canDecrement: _quantity > 1,
                            canIncrement: _quantity < 10, // in: 1...10
                            // Clamp in the handler too, like Stepper(in: 1...10), so fast taps can't overshoot.
                            onDecrement: () => setState(
                              () => _quantity = (_quantity - 1).clamp(1, 10),
                            ),
                            onIncrement: () => setState(
                              () => _quantity = (_quantity + 1).clamp(1, 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Type of medicine (:137-170)
          _Section(
            label: 'Type of Medicine',
            children: [
              Row(
                children: [
                  for (final (i, form) in MedicineForm.values.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: _formTile(form)),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Frequency / food timing (:173-202)
          _Section(
            label: 'Frequency',
            children: [
              _MenuField<MealTiming>(
                key: const Key('add-med-timing'),
                value: _timing,
                options: MealTiming.values,
                labelOf: (t) => t.value,
                onSelected: (v) => setState(() => _timing = v),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Reminder time (:205-228). iOS compact DatePicker → grey time pill that opens a picker.
          _Section(
            label: 'Reminder Time',
            children: [
              _FieldBox(
                child: Row(
                  children: [
                    GestureDetector(
                      key: const Key('add-med-time'),
                      onTap: _pickTime,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x1F767680),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: UiText(
                          DateFormat(
                            'h:mm a',
                            uiDateLocale(context),
                          ).format(_time),
                          style: TextStyle(fontSize: 17, color: p.text),
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Icon(Icons.watch_later, color: AppColors.primaryRed),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Repeat (:231-260)
          _Section(
            label: 'Repeat',
            children: [
              _MenuField<DoseRepeat>(
                key: const Key('add-med-repeat'),
                value: _repeat,
                options: DoseRepeat.values,
                labelOf: (v) => v.label,
                onSelected: (v) => setState(() => _repeat = v),
              ),
              if (_repeat == DoseRepeat.weekly ||
                  _repeat == DoseRepeat.specificDays) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    for (final (index, label) in weekdays.indexed)
                      ChoiceChip(
                        key: ValueKey('add-med-weekday-${index + 1}'),
                        label: UiText(label),
                        selected: _repeat == DoseRepeat.weekly
                            ? _weeklyDay == index + 1
                            : _specificDays.contains(index + 1),
                        onSelected: (selected) => setState(() {
                          final day = index + 1;
                          if (_repeat == DoseRepeat.weekly) {
                            _weeklyDay = day;
                          } else if (selected) {
                            _specificDays.add(day);
                          } else {
                            _specificDays.remove(day);
                          }
                        }),
                      ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),

          // Assign to family member (:263-297)
          _Section(
            label: 'Assign to Family Member',
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final m in store.familyMembers) ...[
                      _memberChip(store, m),
                      const SizedBox(width: 10),
                    ],
                  ],
                ),
              ),
            ],
          ),

          // Save Reminder (:300-319)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 30, 16, 0),
            child: Opacity(
              opacity: _canSave ? 1 : 0.6,
              child: GestureDetector(
                key: const Key('add-med-save'),
                onTap: _canSave ? _save : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.notification_important,
                        color: Colors.white,
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      UiText(
                        'Save Reminder',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _formTile(MedicineForm form) {
    final p = _p;
    final selected = _form == form;
    final fg = selected ? Colors.white : p.text;
    final label =
        form.value[0].toUpperCase() +
        form.value.substring(1); // rawValue.capitalized
    return GestureDetector(
      key: Key('form-${form.value}'),
      onTap: () {
        setState(() => _form = form);
        Haptics.light();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryRed : p.field,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? Colors.transparent
                : p.secondary.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          children: [
            MedicineFormIcon(form: form, color: fg, size: 22),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: UiText(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _memberChip(AppStore store, FamilyMember member) {
    final name = store.memberPickerLabel(member);
    final p = _p;
    final selected = _member?.id == member.id;
    final fg = selected ? Colors.white : p.text;
    return GestureDetector(
      key: Key('assign-${name == member.name ? name : member.id}'),
      onTap: () {
        setState(() => _member = member);
        Haptics.light();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryRed : p.field,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: selected
                ? Colors.transparent
                : p.secondary.withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_circle, size: 16, color: fg),
            const SizedBox(width: 6),
            UiText(
              name,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Padded extends StatelessWidget {
  const _Padded({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: child,
  );
}

/// `VStack(alignment: .leading, spacing: 8) { UiText(label).subheadline.semibold.secondary; … }.padding(.horizontal)`
class _Section extends StatelessWidget {
  const _Section({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return _Padded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiText(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: p.secondary,
            ),
          ),
          for (final c in children) ...[const SizedBox(height: 8), c],
        ],
      ),
    );
  }
}

/// Rounded-14 field box with a hairline border and default 16 padding.
class _FieldBox extends StatelessWidget {
  const _FieldBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.secondary.withValues(alpha: 0.2)),
      ),
      child: child,
    );
  }
}

/// SwiftUI `Menu { … } label: { value + chevron.down }`.
class _MenuField<T> extends StatelessWidget {
  const _MenuField({
    super.key,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onSelected,
    this.fontSize = 16,
    this.fontWeight = FontWeight.w500,
    this.chevronSize = 20,
  });

  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;
  final double fontSize;
  final FontWeight fontWeight;
  final double chevronSize;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return PopupMenuButton<T>(
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem<T>(
            value: o,
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: o == value ? const Icon(Icons.check, size: 18) : null,
                ),
                UiText(labelOf(o)),
              ],
            ),
          ),
      ],
      child: _FieldBox(
        child: Row(
          children: [
            Expanded(
              child: UiText(
                labelOf(value),
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: fontWeight,
                  color: p.text,
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: chevronSize + 6,
              color: p.secondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `Stepper`: grey segmented −|+ control.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.canDecrement,
    required this.canIncrement,
    required this.onDecrement,
    required this.onIncrement,
  });

  final bool canDecrement;
  final bool canIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    Widget half(IconData icon, bool enabled, VoidCallback onTap, Key key) =>
        GestureDetector(
          key: key,
          onTap: enabled ? onTap : null,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 38,
            height: 32,
            child: Icon(
              icon,
              size: 20,
              color: enabled ? p.text : p.secondary.withValues(alpha: 0.4),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: const Color(0x1F767680),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          half(
            Icons.remove,
            canDecrement,
            onDecrement,
            const Key('stepper-minus'),
          ),
          Container(
            width: 1,
            height: 18,
            color: p.secondary.withValues(alpha: 0.3),
          ),
          half(Icons.add, canIncrement, onIncrement, const Key('stepper-plus')),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primaryRed.withValues(alpha: 0.15)
              : (p.isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.05)),
          borderRadius: BorderRadius.circular(100),
        ),
        child: UiText(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: selected ? AppColors.primaryRed : p.text,
          ),
        ),
      ),
    );
  }
}
