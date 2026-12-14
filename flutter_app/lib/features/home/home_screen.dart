import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../emergency/emergency_sheet.dart';
import '../schemes/schemes_sheet.dart';
import '../insurance/insurance_sheet.dart';
import '../savings/savings_sheet.dart';
import '../diet/diet_sheet.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/medicine_form_icon.dart';
import '../../core/theme/motion.dart';
import '../../models/medicine.dart';
import '../../models/scheduled_dose.dart';
import '../../store/app_store.dart';
import '../../store/signatures.dart';
import '../language/language_sheet.dart';
import '../notifications/notification_center_sheet.dart';
import '../profile/pulse_scanner_sheet.dart';
import '../voice/voice_assistant_sheet.dart';
import '../schedule/dose_row_card.dart';
import 'heartbeat_card.dart';

/// Home tab, ported from `HomeDashboardView` (Views/HomeDashboardView.swift:3-517).
/// Number of times the screen's `build` ran; tests use it to prove unrelated store changes do not rebuild it.
@visibleForTesting
int debugHomeBuilds = 0;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _filter = 0; // 0: All, 1: Pending, 2: Taken (:9)
  Timer? _clockTimer;
  Timer? _showVoiceTimer;
  final _showFloatingVoice = ValueNotifier(true);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshClock);
    _scheduleClockRefresh();
  }

  void _scheduleClockRefresh() {
    final now = context.read<AppStore>().now;
    final nextHour = DateTime(now.year, now.month, now.day, now.hour + 1);
    _clockTimer?.cancel();
    _clockTimer = Timer(nextHour.difference(now), _refreshClock);
  }

  void _refreshClock() {
    setState(() {});
    _scheduleClockRefresh();
  }

  bool _updateFloatingVoice(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _showVoiceTimer?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showFloatingVoice.value = false;
      });
    } else if (notification is ScrollEndNotification) {
      _showVoiceTimer?.cancel();
      _showVoiceTimer = Timer(const Duration(milliseconds: 80), () {
        _showFloatingVoice.value = true;
      });
    }
    return false;
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _showVoiceTimer?.cancel();
    _showFloatingVoice.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  Palette get _p => Palette.of(context);

  /// `filteredDoses` (:13-22).
  List<ScheduledDose> _filtered(AppStore s) => switch (_filter) {
    1 => s.myDoses.where((d) => !d.isTaken).toList(),
    2 => s.myDoses.where((d) => d.isTaken).toList(),
    _ => s.myDoses,
  };

  /// `criticalMedicineAlert` (:25-27): first medicine that is low on stock or expiring soon.
  Medicine? _critical(AppStore s) {
    for (final m in s.medicines) {
      if (m.isLowStock || m.isExpiringSoon(s.now)) return m;
    }
    return null;
  }

  /// Screens that are ported in later slices: say which one instead of doing nothing.

  /// Take Now → toggle + "Dose Confirmed" alert (:266-270, :511-515).
  Future<void> _takeNow(AppStore store, ScheduledDose next) async {
    store.toggleDoseTaken(next.id);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: UiText(store.tr('Dose Confirmed')),
        content: UiText(
          '${medicineText(context, next.medicineName)} marked as successfully taken.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const UiText('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppStore, int>((s) => s.homeSignature);
    final store = context.read<AppStore>();
    debugHomeBuilds++;
    final critical = _critical(store);
    // Home is this phone's person's day; the Schedule tab shows the whole family.
    final mine = store.myDoses;
    final next = store.myNextDose();
    final allTaken = mine.every((d) => d.isTaken);
    final takenCount = mine.where((d) => d.isTaken).length;
    final filtered = _filtered(store);

    return Scaffold(
      backgroundColor: _p.screen,
      resizeToAvoidBottomInset: false,
      extendBody: true,
      bottomNavigationBar: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            heightFactor: 1,
            child: ValueListenableBuilder<bool>(
              valueListenable: _showFloatingVoice,
              builder: (context, visible, child) {
                return IgnorePointer(
                  ignoring: !visible,
                  child: ExcludeSemantics(
                    excluding: !visible,
                    child: AnimatedOpacity(
                      opacity: visible ? 1 : 0,
                      duration: Motion.of(context)
                          ? const Duration(milliseconds: 90)
                          : Duration.zero,
                      child: child,
                    ),
                  ),
                );
              },
              child: _AskVoiceButton(
                onTap: () {
                  Haptics.medium();
                  showVoiceAssistant(context);
                },
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: _updateFloatingVoice,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(store),
                const SizedBox(height: 4),
                HeartbeatCard(onScan: () => showPulseScanner(context)),
                if (critical != null) ...[
                  const SizedBox(height: 16),
                  _alertStrip(store, critical),
                ],
                const SizedBox(height: 6),
                if (mine.isEmpty)
                  const _NoDosesCard()
                else if (next != null && !allTaken)
                  _NextMedicineCard(
                    store: store,
                    next: next,
                    onTake: () => _takeNow(store, next),
                  )
                else
                  const _AllDoneCard(),
                const SizedBox(height: 8),
                // Today's Schedule (:431-494)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                UiText(
                                  store.tr("Today's Schedule"),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: _p.text,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                UiText(
                                  '$takenCount of ${mine.length} completed',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: _p.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          GestureDetector(
                            key: const Key('home-view-all'),
                            onTap: () {
                              Haptics.light();
                              store.selectedTab = 1;
                            },
                            child: Row(
                              children: [
                                UiText(
                                  store.tr('View All'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryRed,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const Icon(
                                  Icons.chevron_right,
                                  size: 14,
                                  color: AppColors.primaryRed,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // Scrolls instead of overflowing with large system fonts.
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterChip(
                              key: const Key('filter-all'),
                              title: 'All (${mine.length})',
                              selected: _filter == 0,
                              onTap: () => setState(() => _filter = 0),
                            ),
                            const SizedBox(width: 6),
                            _FilterChip(
                              key: const Key('filter-pending'),
                              title: 'Pending (${mine.length - takenCount})',
                              selected: _filter == 1,
                              onTap: () => setState(() => _filter = 1),
                            ),
                            const SizedBox(width: 6),
                            _FilterChip(
                              key: const Key('filter-taken'),
                              title: 'Taken ($takenCount)',
                              selected: _filter == 2,
                              onTap: () => setState(() => _filter = 2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (filtered.isEmpty && mine.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: UiText(
                            'No medications match this filter.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: _p.secondary,
                            ),
                          ),
                        )
                      else
                        for (final (i, dose) in filtered.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          DoseRowCard(
                            key: ValueKey('home-${dose.id}'),
                            compact: true,
                            dose: dose,
                            medicine: store.medicineById(dose.medicineId),
                            onToggle: () => store.toggleDoseTaken(dose.id),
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
                _section('Featured Services', [
                  _FeatureTile(
                    key: const Key('tile-govt'),
                    title: 'Govt Schemes',
                    subtitle: 'Ayushman & More',
                    icon: Icons.account_balance,
                    color: const Color(0xFFF59E0B),
                    onTap: () => showGovtSchemes(context),
                  ),
                  _FeatureTile(
                    key: const Key('tile-vault'),
                    title: 'Med Vault',
                    subtitle: '${store.medicalDocuments.length} Records',
                    icon: Icons.folder,
                    color: const Color(0xFF0EA5E9), // AppTheme.infoBlue
                    onTap: () => store.selectedTab = 3,
                  ),
                  _FeatureTile(
                    key: const Key('tile-family'),
                    title: 'Family Sync',
                    subtitle: store.familyMembers.length == 1
                        ? '1 profile'
                        : '${store.familyMembers.length} profiles',
                    icon: Icons.group,
                    color: AppColors.quantumPurple,
                    onTap: () => store.selectedTab = 5,
                  ),
                ]),
                const SizedBox(height: 16),
                _section('Health & Savings', [
                  _FeatureTile(
                    key: const Key('tile-insurance'),
                    title: 'Insurance',
                    subtitle: '${store.insurancePolicies.length} Policies',
                    icon: Icons.shield,
                    color: AppColors.cyberCyan,
                    onTap: () => showInsuranceVault(context),
                  ),
                  _FeatureTile(
                    key: const Key('tile-savings'),
                    title: 'Save on Meds',
                    subtitle: 'Nearby pharmacies',
                    icon: Icons.sell,
                    color: AppColors.neonGreen,
                    onTap: () => showMedicineSavings(context),
                  ),
                  _FeatureTile(
                    key: const Key('tile-diet'),
                    title: 'Diet Plan',
                    subtitle: 'Meal examples',
                    icon: Icons.restaurant,
                    color: AppColors.alertOrange,
                    onTap: () => showDietPlan(context),
                  ),
                ]),
                Builder(
                  // Use the overlay height as end-of-scroll clearance.
                  builder: (context) => SizedBox(
                    height: 16 + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(AppStore store) {
    final p = _p;
    final profile = InkWell(
      key: const Key('home-avatar'),
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Haptics.light();
        store.selectedTab = 6;
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.accentSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(Icons.person_outline, size: 21, color: p.accent),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText(
                    '${store.greeting()},',
                    style: TextStyle(fontSize: 13, color: p.secondary),
                  ),
                  Text(
                    store.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final actions = Row(
      key: const Key('home-header-actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _headerAction(
          key: const Key('home-sos'),
          label: 'SOS',
          text: 'SOS',
          foreground: p.accent,
          background: p.accentSurface,
          onTap: () {
            Haptics.warning();
            showEmergencyHelp(context);
          },
        ),
        const SizedBox(width: 4),
        _headerAction(
          key: const Key('home-language'),
          label: 'Language',
          text: store.currentLanguage.shortLabel,
          foreground: p.text,
          onTap: () {
            Haptics.light();
            showLanguageSheet(context);
          },
        ),
        const SizedBox(width: 4),
        _headerAction(
          key: const Key('home-bell'),
          label: 'Notifications',
          foreground: p.text,
          icon: Icons.notifications_none_rounded,
          badge: store.unreadNotificationsCount,
          onTap: () {
            Haptics.light();
            showNotificationCenter(context);
          },
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 304 ||
              MediaQuery.textScalerOf(context).scale(16) > 20) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [profile, const SizedBox(height: 4), actions],
            );
          }
          return Row(
            children: [
              Expanded(child: profile),
              const SizedBox(width: 8),
              actions,
            ],
          );
        },
      ),
    );
  }

  Widget _headerAction({
    required Key key,
    required String label,
    required Color foreground,
    required VoidCallback onTap,
    String? text,
    IconData? icon,
    Color? background,
    int badge = 0,
  }) {
    final p = _p;
    return Semantics(
      label: uiCopy(context, label),
      button: true,
      child: Material(
        color: background ?? p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: background == null ? p.line : Colors.transparent,
          ),
        ),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                child: icon == null
                    ? UiText(
                        text!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      )
                    : Badge(
                        key: badge > 0 ? const Key('home-bell-badge') : null,
                        isLabelVisible: badge > 0,
                        backgroundColor: AppColors.primaryRed,
                        label: Text(badge > 99 ? '99+' : '$badge'),
                        child: Icon(icon, color: foreground, size: 20),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // MARK: Low stock / expiry strip (:175-208)
  Widget _alertStrip(AppStore store, Medicine m) {
    final color = m.isLowStock ? AppColors.alertOrange : AppColors.primaryRed;
    final detail = m.isLowStock
        ? '${m.stockCount} pills left'
        : m.expiryStatusString(store.now);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(
            m.isLowStock ? Icons.warning_rounded : Icons.hourglass_bottom,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: UiText(
              '${medicineText(context, m.name)}: ${store.tr(detail)}',
              key: const Key('home-alert-text'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _p.text,
              ),
            ),
          ),
          GestureDetector(
            key: const Key('home-alert-refill'),
            onTap: () => store.refillMedicine(m.id, amount: 30),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(100),
              ),
              child: const UiText(
                '+30 Refill',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UiText(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: _p.text,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (i, t) in tiles.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: t),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Hero "Next Medicine" card (:211-311).
class _NextMedicineCard extends StatelessWidget {
  const _NextMedicineCard({
    required this.store,
    required this.next,
    required this.onTake,
  });

  final AppStore store;
  final ScheduledDose next;
  final VoidCallback onTake;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        key: const Key('home-next-card'),
        decoration: BoxDecoration(
          gradient: AppColors.heroRedGradient,
          borderRadius: BorderRadius.circular(16),
        ),
        child: _NextMedicineSweep(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _CountdownRing(store: store, next: next),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              UiText(
                                'Next Medicine',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: UiText(
                                  '• ${next.assignedMemberName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            medicineText(context, next.medicineName),
                            key: const Key('home-next-name'),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          UiText(
                            next.doseDescription,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.25)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.watch_later,
                      size: 13,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 5),
                    UiText(
                      next.timeString,
                      style: mono(13, FontWeight.bold, Colors.white),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: GestureDetector(
                          key: const Key('home-take-now'),
                          onTap: onTake,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.check_circle,
                                  size: 14,
                                  color: AppColors.primaryRed,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: UiText(
                                    store.tr('Take Now'),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primaryRed,
                                    ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Repaints the original moving highlight behind the card's fixed content.
class _NextMedicineSweep extends StatefulWidget {
  const _NextMedicineSweep({required this.child});

  final Widget child;

  @override
  State<_NextMedicineSweep> createState() => _NextMedicineSweepState();
}

class _NextMedicineSweepState extends State<_NextMedicineSweep>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context)) {
      if (!_sweep.isAnimating) _sweep.repeat();
    } else {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (Motion.of(context))
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('home-next-sweep'),
                painter: _NextMedicineSweepPainter(_sweep),
              ),
            ),
          ),
        ),
      widget.child,
    ],
  );
}

class _NextMedicineSweepPainter extends CustomPainter {
  _NextMedicineSweepPainter(this.motion) : super(repaint: motion);

  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    final travel = Curves.easeInOut.transform(motion.value) * 2 - 1;
    final width = size.width;
    final height = size.height;
    final bounds = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(16)),
    );

    final beam = Rect.fromCenter(
      center: Offset.zero,
      width: width * 1.2,
      height: height * 2.4,
    );
    canvas.save();
    canvas.translate(
      width * (0.5 + 1.4 * travel),
      height * (0.5 + 1.4 * travel),
    );
    canvas.rotate(25 * math.pi / 180);
    canvas.drawRect(
      beam,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.transparent,
            Color(0x1FFFFFFF),
            Color(0xA6FFFFFF),
            Color(0x1FFFFFFF),
            Colors.transparent,
          ],
        ).createShader(beam),
    );
    canvas.restore();

    final flare = Offset(
      width / 2 + travel * (width / 2 + 80),
      height / 2 + travel * (height / 2 + 55),
    );
    canvas.drawCircle(
      flare,
      45,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xEBFFFFFF), Color(0x59FFFFFF), Colors.transparent],
        ).createShader(Rect.fromCircle(center: flare, radius: 45)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NextMedicineSweepPainter oldDelegate) =>
      motion != oldDelegate.motion;
}

/// The pill icon inside a thin ring that fills as the dose time gets closer (full when it is
/// time). The window starts at the previous dose today, or 4 hours before, whichever is later.
/// Updates every 30 seconds; no looping motion.
class _CountdownRing extends StatefulWidget {
  const _CountdownRing({required this.store, required this.next});

  final AppStore store;
  final ScheduledDose next;

  @override
  State<_CountdownRing> createState() => _CountdownRingState();
}

class _CountdownRingState extends State<_CountdownRing> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  double get _progress {
    final now = widget.store.now;
    final due = widget.next.scheduledTime;
    var start = due.subtract(const Duration(hours: 4));
    for (final d in widget.store.myDoses) {
      if (d.scheduledTime.isBefore(due) && d.scheduledTime.isAfter(start)) {
        start = d.scheduledTime;
      }
    }
    final total = due.difference(start).inSeconds;
    if (total <= 0) return 1;
    return (now.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    return SizedBox(
      key: const Key('home-countdown-ring'),
      width: 42,
      height: 42,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.18),
            ),
          ),
          // The ring eases to its new value instead of jumping.
          TweenAnimationBuilder<double>(
            tween: Tween(end: progress),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => CustomPaint(
              size: const Size.square(42),
              painter: _RingPainter(value),
            ),
          ),
          const MedicineFormIcon(
            form: MedicineForm.capsule,
            color: Colors.white,
            size: 20,
          ), // pill.fill
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1.5);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white.withValues(alpha: 0.28);
    canvas.drawArc(rect, 0, 2 * math.pi, false, track);
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}

/// Shown when this phone's person has no medicines today.
class _NoDosesCard extends StatelessWidget {
  const _NoDosesCard();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      key: const Key('home-no-doses'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(14),
      decoration: liquidGlassDecoration(
        radius: 16,
        elevation: 3,
        dark: p.isDark,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryRed.withValues(alpha: 0.12),
            ),
            child: const Icon(
              Icons.medication_outlined,
              color: AppColors.primaryRed,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(
                  'No medicines for you today',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                UiText(
                  'Tap Scan or + in Schedule to add yours. Family medicines are in Schedule.',
                  style: TextStyle(fontSize: 12, color: p.secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "All Doses Completed!" card (:313-339).
class _AllDoneCard extends StatelessWidget {
  const _AllDoneCard();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      key: const Key('home-all-done'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(12),
      decoration: liquidGlassDecoration(
        radius: 16,
        accent: AppColors.neonGreen,
        elevation: 3,
        dark: p.isDark,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.neonGreen.withValues(alpha: 0.2),
            ),
            child: const Icon(
              Icons.verified,
              size: 22,
              color: AppColors.neonGreen,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(
                  'All Doses Completed!',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                UiText(
                  '100% adherence score achieved for today.',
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

/// `SleekSquareFeatureCard` (:520-567).
class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return GestureDetector(
      onTap: () {
        Haptics.medium();
        onTap();
      },
      child: Container(
        height: 82,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: liquidGlassDecoration(
          radius: 16,
          accent: color,
          elevation: 3,
          dark: p.isDark,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: p.isDark ? 0.22 : 0.14),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown, // minimumScaleFactor(0.8)
              child: UiText(
                title,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: p.text,
                ),
              ),
            ),
            const SizedBox(height: 1),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: UiText(
                subtitle,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: p.secondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `FilterStatusButton` (HomeDashboardView.swift:874-901).
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return GestureDetector(
      onTap: () {
        Haptics.light();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? p.accentSurface : p.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? Colors.transparent : p.line),
        ),
        child: UiText(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: selected ? p.accent : p.secondary,
          ),
        ),
      ),
    );
  }
}

/// `AskVoiceFloatingButton` (:570-670): purple orb with a waveform, frosted capsule, breathing halo.
class _AskVoiceButton extends StatefulWidget {
  const _AskVoiceButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_AskVoiceButton> createState() => _AskVoiceButtonState();
}

class _AskVoiceButtonState extends State<_AskVoiceButton>
    with SingleTickerProviderStateMixin {
  static const _purple = Color(0xFFA855F7);
  static const _cyan = Color(0xFF00DCFF);

  late final _breath = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context)) {
      if (!_breath.isAnimating) _breath.repeat();
    } else {
      _breath.stop();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final capsule = BorderRadius.circular(100);
    const fillOpacity = 0.94;
    return Semantics(
      button: true,
      label: uiCopy(context, 'Ask Voice'),
      hint: uiCopy(context, 'Opens the AI voice health assistant'),
      child: GestureDetector(
        key: const Key('home-ask-voice'),
        onTap: widget.onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Breathing halo: scale 1 → 1.14, opacity 0.7 → 0 (:653-658, :665-667)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _breath,
                builder: (context, _) {
                  final t = Curves.easeOut.transform(_breath.value);
                  return Transform.scale(
                    scale: 1 + 0.14 * t,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: capsule,
                        border: Border.all(
                          color: _purple.withValues(
                            alpha: 0.45 * (0.7 * (1 - t)) / 0.7,
                          ),
                          width: 2,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              constraints: BoxConstraints(
                maxWidth: math.max(
                  0,
                  MediaQuery.sizeOf(context).width -
                      MediaQuery.paddingOf(context).horizontal -
                      32,
                ),
              ),
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              decoration: BoxDecoration(
                borderRadius: capsule,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(
                      _purple.withValues(alpha: p.isDark ? 0.28 : 0.20),
                      p.isDark ? const Color(0xFF141A2A) : Colors.white,
                    ).withValues(alpha: fillOpacity),
                    Color.alphaBlend(
                      _cyan.withValues(alpha: p.isDark ? 0.16 : 0.10),
                      p.isDark ? const Color(0xFF141A2A) : Colors.white,
                    ).withValues(alpha: fillOpacity),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: p.isDark ? 0.55 : 0.95),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _purple.withValues(alpha: 0.35),
                    blurRadius: 28,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFFB45AFF),
                          Color(0xFF7828E6),
                        ], // quantumPurpleGradient
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.55),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _purple.withValues(alpha: 0.55),
                          blurRadius: 16,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.graphic_eq,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UiText(
                          'Ask Voice',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 1),
                        UiText(
                          'AI Health Chat',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: p.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
