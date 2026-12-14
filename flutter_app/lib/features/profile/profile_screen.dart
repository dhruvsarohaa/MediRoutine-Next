import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../emergency/emergency_sheet.dart';

import '../../core/api/api_client.dart';
import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_logo.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/vital.dart';
import '../../store/app_store.dart';
import '../health/health_check_screen.dart';
import '../family/family_photo.dart';
import 'add_vital_sheet.dart';
import 'preferences_card.dart';
import 'privacy_sheet.dart';
import 'pulse_scanner_sheet.dart';
import 'vital_widgets.dart';
import 'wristband_sheet.dart';

Future<void> showLoggedVitals(BuildContext context, VitalType? type) =>
    showIosSheet<void>(
      context,
      (_) => ReferenceSheet(
        title: type?.value ?? 'Vitals',
        child: _LoggedVitalHistory(type: type),
      ),
    );

class _LoggedVitalHistory extends StatelessWidget {
  const _LoggedVitalHistory({this.type});

  final VitalType? type;

  @override
  Widget build(BuildContext context) {
    final records = context.watch<AppStore>().loggedVitals(type).toList();
    final dates = DateFormat.yMMMd(uiDateLocale(context));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (records.isEmpty) const UiText('No readings logged yet.'),
        if (type != null && records.length > 1)
          SizedBox(
            height: 124,
            child: DynamicSplineChart(
              records: records.take(7).toList().reversed.toList(),
              vitalType: type!,
            ),
          ),
        for (final record in records)
          ListTile(
            key: ValueKey(record.id),
            leading: Icon(record.type.icon, color: record.type.color),
            title: UiText(record.type.value),
            subtitle: Text(dates.format(record.date)),
            trailing: Text('${record.displayValue} ${record.type.unit}'),
          ),
      ],
    );
  }
}

/// `ProfileView` (Views/ProfileView.swift:3-816): avatar header, the Health Telemetry /
/// Account & Care switcher and both sections.
///
/// Wording changes against Swift are listed in `migration/05_slice_s7_profile_vitals.md`.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _section = 0; // 0: Health Telemetry, 1: Account & Care
  String _vitalTab = 'Vitals';
  VitalType _chartType = VitalType.heartRate;

  static const _vitalTabs = ['Vitals', 'Steps', 'Sleep', 'Weight'];

  Palette get _p => Palette.of(context);

  /// `averageValueText` (:27-35). For blood pressure only the systolic numbers are averaged.
  String _average(List<VitalRecord> records) {
    final values = [for (final r in records) r.value];
    final avg = values.reduce((a, b) => a + b) / values.length;
    if (_chartType == VitalType.temperature) {
      return '${formatFixed(avg, 1)} ${_chartType.unit}';
    }
    return '${avg.toInt()} ${_chartType.unit}';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    return ColoredBox(
      color: _p.screen,
      child: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            children: [
              const SizedBox(height: 12),
              _header(store),
              const SizedBox(height: 18),
              _switcher(),
              const SizedBox(height: 18),
              if (_section == 0) _telemetry(store) else _account(store),
            ],
          ),
        ),
      ),
    );
  }

  // MARK: Header (:41-100)

  Widget _header(AppStore store) {
    final w = store.connectedWristband;
    final syncColor = w.isConnected ? AppColors.neonGreen : Colors.orange;
    final syncText = w.isConnected
        ? (w.isAppleWatch ? 'Apple Watch Synced' : 'Wristband Synced')
        : (w.isAppleWatch ? 'Apple Watch Paired' : 'Wristband Disconnected');
    Widget chip(Widget child, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
      ),
      child: child,
    );
    return Column(
      children: [
        FamilyPhoto(
          member: store.thisPhoneProfile,
          size: 68,
          borderRadius: 16,
          fallback: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: _p.accentSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.person_outline, size: 36, color: _p.accent),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          store.userName,
          key: const Key('profile-name'),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: _p.text,
          ),
        ),
        const SizedBox(height: 2),
        for (final line in [store.userEmail, store.userPhone])
          if (line.trim().isNotEmpty)
            UiText(
              line,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: _p.secondary,
              ),
            ),
        const ProfilePhotoAction(),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (store.userBloodGroup.trim().isNotEmpty)
                chip(
                  UiText(
                    'Blood: ${store.userBloodGroup}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryRed,
                    ),
                  ),
                  AppColors.primaryRed,
                ),
              chip(
                UiText(
                  [
                    if (store.userAge != null) 'Age ${store.userAge}',
                    store.userConditions.isEmpty
                        ? 'General'
                        : store.userConditions.join(', '),
                  ].join(' • '),
                  key: const Key('profile-age-conditions'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _p.secondary,
                  ),
                ),
                _p.secondary,
              ),
              GestureDetector(
                key: const Key('profile-wristband-chip'),
                onTap: () {
                  Haptics.light();
                  showWristbandSheet(context);
                },
                child: chip(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: syncColor,
                        ),
                      ),
                      const SizedBox(width: 4),
                      UiText(
                        '$syncText (demo)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: syncColor,
                        ),
                      ),
                    ],
                  ),
                  syncColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // MARK: Switcher (:102-151)

  Widget _switcher() {
    Widget seg(int index, Key key, IconData icon, String label) {
      final on = _section == index;
      return Expanded(
        child: GestureDetector(
          key: key,
          onTap: () {
            Haptics.light();
            setState(() => _section = index);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: on ? _p.accentSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15, color: on ? _p.accent : _p.secondary),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: UiText(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: on ? _p.accent : _p.secondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _p.card,
        border: Border.all(color: _p.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          seg(
            0,
            const Key('profile-seg-telemetry'),
            Icons.monitor_heart_outlined,
            'Health Telemetry',
          ),
          const SizedBox(width: 6),
          seg(
            1,
            const Key('profile-seg-account'),
            Icons.settings,
            'Account & Care',
          ),
        ],
      ),
    );
  }

  // MARK: Health telemetry (:153-416)

  Widget _telemetry(AppStore store) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: UiText(
                              'Biometric Telemetry',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: _p.text,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.neonGreen,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    UiText(
                      // Swift: "Real-time clinical vitals & sync" (nothing here is real-time or clinical)
                      'Vitals you have logged',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _p.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: GestureDetector(
                  key: const Key('profile-pulse'),
                  onTap: () {
                    Haptics.light();
                    showPulseScanner(context);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: liquidGlassDecoration(
                      radius: 12,
                      elevation: 3,
                      dark: _p.isDark,
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.monitor_heart_outlined,
                          size: 15,
                          color: AppColors.primaryRed,
                        ),
                        SizedBox(width: 4),
                        Flexible(
                          child: UiText(
                            'Pulse',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryRed,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: GestureDetector(
                  key: const Key('profile-log'),
                  onTap: () {
                    Haptics.medium();
                    showAddVitalSheet(context);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      gradient: AppColors.heroRedGradient,
                      borderRadius: BorderRadius.circular(100),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primaryRed.withValues(alpha: 0.35),
                          blurRadius: 5,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 15, color: Colors.white),
                        SizedBox(width: 4),
                        Flexible(
                          child: UiText(
                            'Log',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final (i, tab) in _vitalTabs.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _vitalTabPill(tab)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        switch (_vitalTab) {
          'Steps' => _logCard(
            store,
            type: VitalType.steps,
            title: 'Daily Step Log',
            badge: 'Goal: 10,000',
            badgeColor: _p.secondary,
            accent: Colors.orange,
            valueText: (v) => '${v.toInt()}',
            caption: 'Latest logged steps',
            rightText: (latest, avg) =>
                '${math.min(100, (latest / 10000 * 100).toInt())}% of goal',
            rightCaption: 'Average of logs: ',
            avgText: (avg) => '${avg.toInt()}',
          ),
          'Sleep' => _logCard(
            store,
            type: VitalType.sleep,
            title: 'Sleep Log',
            badgeFor: (latest) => VitalRecord.calculateStatus(
              type: VitalType.sleep,
              value: latest,
            ),
            badgeColor: AppColors.quantumPurple,
            accent: AppColors.quantumPurple,
            valueText: (v) => '${formatFixed(v, 1)} hrs',
            caption: 'Latest logged sleep',
            rightText: (latest, avg) => '${formatFixed(avg, 1)} hrs',
            rightCaption: 'Average of logs',
            avgText: (avg) => formatFixed(avg, 1),
          ),
          'Weight' => _weightCard(store),
          _ => _vitalsGrid(store),
        },
      ],
    );
  }

  Widget _vitalTabPill(String tab) {
    final on = _vitalTab == tab;
    return GestureDetector(
      key: Key('vital-tab-$tab'),
      onTap: () {
        Haptics.light();
        setState(() => _vitalTab = tab);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: on
              ? AppColors.primaryRed
              : (_p.isDark ? const Color(0xFF182032) : Colors.white),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: on ? 0.15 : 0.02),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: UiText(
          tab,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: on ? Colors.white : _p.secondary,
          ),
        ),
      ),
    );
  }

  Widget _vitalsGrid(AppStore store) {
    Widget card(VitalType t) {
      final latest = store.loggedVitals(t).firstOrNull;
      return DynamicVitalCard(
        key: Key('vital-card-${t.name}'),
        type: t,
        valueText: latest?.displayValue,
        unit: t.unit,
        status: latest?.status,
        isSelected: _chartType == t,
        onSelect: () => setState(() => _chartType = t),
      );
    }

    final records = store
        .loggedVitals(_chartType)
        .take(7)
        .toList()
        .reversed
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: card(VitalType.heartRate)),
                  const SizedBox(width: 12),
                  Expanded(child: card(VitalType.bloodPressure)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: card(VitalType.bloodSugar)),
                  const SizedBox(width: 12),
                  Expanded(child: card(VitalType.temperature)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.all(16),
          decoration: liquidGlassDecoration(
            radius: 20,
            elevation: 4,
            dark: _p.isDark,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        UiText(
                          '${_chartType.value} Telemetry',
                          key: const Key('profile-chart-title'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _p.text,
                          ),
                        ),
                        if (records.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          UiText(
                            _chartType == VitalType.bloodPressure
                                ? 'Average systolic: ${_average(records)}'
                                : 'Average: ${_average(records)}',
                            key: const Key('profile-chart-average'),
                            style: mono(12, FontWeight.w600, _chartType.color),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (records.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _p.secondary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: UiText(
                        // Swift: "7-Day Trend" (it plots the last 7 readings, whatever their dates)
                        'Last 7 readings',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _p.secondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 130,
                child: records.isEmpty
                    ? const Center(child: UiText('No readings logged yet.'))
                    : DynamicSplineChart(
                        key: const Key('profile-chart'),
                        records: records,
                        vitalType: _chartType,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Steps and Sleep cards (:308-378). Swift shows invented extras ("6.2 km", "380 kcal burned",
  /// "Deep sleep: 2h 15m", "92% Score") and a made-up default value when nothing is logged; this
  /// port shows only what you logged and numbers calculated from it.
  Widget _logCard(
    AppStore store, {
    required VitalType type,
    required String title,
    String? badge,
    String Function(double latest)? badgeFor,
    required Color badgeColor,
    required Color accent,
    required String Function(double v) valueText,
    required String caption,
    required String Function(double latest, double avg) rightText,
    required String rightCaption,
    required String Function(double avg) avgText,
  }) {
    final history = store.loggedVitals(type).take(7).toList();
    final latest = history.firstOrNull?.value;
    final avg = history.isEmpty
        ? null
        : history.map((r) => r.value).reduce((a, b) => a + b) / history.length;
    return _statCard(
      accent: accent,
      title: title,
      badge: latest == null ? (badge ?? '') : (badge ?? badgeFor!(latest)),
      badgeColor: badgeColor,
      value: latest == null ? '--' : valueText(latest),
      caption: latest == null
          ? 'Nothing logged yet. Tap Log to add one.'
          : caption,
      right: latest == null ? '--' : rightText(latest, avg!),
      rightCaption: latest == null
          ? ''
          : type == VitalType.steps
          ? '$rightCaption${avgText(avg!)}'
          : rightCaption,
    );
  }

  /// Weight card (:379-415). Swift shows "BMI 21.8 (Healthy)", "Target: 66.0 kg" and "-1.2 kg past
  /// 30 days" as fixed text (no height is stored, so BMI cannot be calculated); here the change is
  /// the difference between your last two logged weights.
  Widget _weightCard(AppStore store) {
    final logs = store.loggedVitals(VitalType.weight).take(2).toList();
    final latest = logs.isEmpty ? null : logs.first.value;
    final delta = logs.length < 2 ? null : logs[0].value - logs[1].value;
    return _statCard(
      accent: AppColors.cyberCyan,
      title: 'Weight Log',
      badge: latest == null ? '' : 'Logged',
      badgeColor: AppColors.cyberCyan,
      value: latest == null ? '--' : '${formatFixed(latest, 1)} kg',
      caption: latest == null
          ? 'Nothing logged yet. Tap Log to add one.'
          : 'Latest logged weight',
      right: delta == null
          ? '--'
          : '${delta > 0 ? '+' : ''}${formatFixed(delta, 1)} kg',
      rightCaption: delta == null ? '' : 'Since previous log',
    );
  }

  Widget _statCard({
    required Color accent,
    required String title,
    required String badge,
    required Color badgeColor,
    required String value,
    required String caption,
    required String right,
    required String rightCaption,
  }) {
    return Container(
      key: Key('stat-card-$title'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(18),
      decoration: liquidGlassDecoration(
        radius: 20,
        elevation: 4,
        dark: _p.isDark,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: UiText(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _p.text,
                  ),
                ),
              ),
              UiText(
                badge,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: badgeColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: UiText(
                        value,
                        key: const Key('stat-value'),
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    UiText(
                      caption,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _p.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  UiText(
                    right,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: _p.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  UiText(
                    rightCaption,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: _p.secondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // MARK: Account & care (:417-790)

  Widget _sectionTitle(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: UiText(
        t,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: _p.secondary,
        ),
      ),
    ),
  );

  Widget _iconCircle(IconData icon, Color color) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color.withValues(alpha: 0.15),
    ),
    child: Icon(icon, color: color, size: 20),
  );

  Widget _linkRow({
    required Key key,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool chevron = true,
  }) => GestureDetector(
    key: key,
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Row(
      children: [
        _iconCircle(icon, color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiText(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _p.text,
                ),
              ),
              const SizedBox(height: 2),
              UiText(
                subtitle,
                style: TextStyle(fontSize: 12, color: _p.secondary),
              ),
            ],
          ),
        ),
        if (chevron) Icon(Icons.chevron_right, color: _p.secondary),
      ],
    ),
  );

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: liquidGlassDecoration(
      radius: 18,
      elevation: 5,
      dark: _p.isDark,
    ),
    child: Column(
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0)
            Divider(height: 24, color: _p.secondary.withValues(alpha: 0.25)),
          c,
        ],
      ],
    ),
  );

  Widget _account(AppStore store) {
    final w = store.connectedWristband;
    final stateColor = w.isConnected ? AppColors.neonGreen : _p.secondary;
    Widget dot(Color c) => Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              _sectionTitle('Connected Services & Care'),
              _card([
                _linkRow(
                  key: const Key('link-family'),
                  icon: Icons.group,
                  color: AppColors.quantumPurple,
                  title: 'Family Circle & Sync',
                  subtitle:
                      '${store.familyMembers.length} family members connected',
                  onTap: () {
                    Haptics.light();
                    store.selectedTab = 5;
                  },
                ),
                _linkRow(
                  key: const Key('link-vault'),
                  icon: Icons.folder,
                  color: const Color(0xFF0284C7), // AppTheme.infoBlue
                  title: 'Medical History Vault',
                  // Swift: "encrypted medical documents"; this app does not encrypt them.
                  subtitle:
                      '${store.medicalDocuments.length} medical documents saved on this device',
                  onTap: () {
                    Haptics.light();
                    store.selectedTab = 3;
                  },
                ),
                _linkRow(
                  key: const Key('link-doctors'),
                  icon: Icons.medical_services_outlined,
                  color: AppColors.primaryRed,
                  title: 'Doctor Consultations',
                  subtitle:
                      '${store.doctors.length} doctors, ${store.appointments.length} active bookings',
                  onTap: () {
                    Haptics.light();
                    store.selectedTab = 2;
                  },
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const PreferencesCard(),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              _sectionTitle('Safety & Support'),
              _card([
                _linkRow(
                  key: const Key('profile-sos'),
                  icon: Icons.add,
                  color: Colors.red,
                  title: 'Emergency Help & SOS',
                  // Swift: "112 / 108 direct dispatch"
                  subtitle: 'Emergency numbers 112 / 108',
                  onTap: () => showEmergencyHelp(context),
                ),
                _linkRow(
                  key: const Key('profile-privacy'),
                  icon: Icons.verified_user,
                  color: Colors.green,
                  title: 'Privacy & Medical Data',
                  subtitle: 'Privacy policy and deletion requests',
                  onTap: () => showPrivacySheet(context),
                ),
                GestureDetector(
                  key: const Key('profile-wristband-row'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.medium();
                    showWristbandSheet(context);
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              const Color(0xFF2DD4FF).withValues(alpha: 0.18),
                              const Color(0xFF0E6EF0).withValues(alpha: 0.18),
                            ],
                          ),
                        ),
                        child: const Icon(
                          Icons.watch,
                          size: 20,
                          color: Color(0xFF0E6EF0),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: UiText(
                                    'Apple Watch & Wearable Sync',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: _p.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                dot(stateColor),
                              ],
                            ),
                            const SizedBox(height: 2),
                            UiText(
                              w.isConnected
                                  ? '${w.name} • ${w.batteryLevel}% Battery (demo)'
                                  : 'Demo wearable: tap to pair',
                              style: TextStyle(
                                fontSize: 12,
                                color: _p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: _p.secondary),
                    ],
                  ),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              _sectionTitle('Apple Watch & Smart Wearables'),
              GestureDetector(
                key: const Key('profile-wearable-card'),
                onTap: () {
                  Haptics.medium();
                  showWristbandSheet(context);
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: liquidGlassDecoration(
                    radius: 18,
                    elevation: 3,
                    dark: _p.isDark,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF2DD4FF),
                              Color(0xFF0E7DF8),
                              Color(0xFF02288C),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.85),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0E7DF8)
                                  .withValues(alpha: 0.35),
                              blurRadius: 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.watch,
                          size: 22,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              children: [
                                UiText(
                                  w.isAppleWatch
                                      ? 'Apple Watch Telemetry'
                                      : 'Wristband Telemetry',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: _p.text,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: stateColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(100),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      dot(stateColor),
                                      const SizedBox(width: 4),
                                      UiText(
                                        w.isConnected ? 'Demo' : 'Pair',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: stateColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            UiText(
                              // Swift: "Live HR 72 BPM & 8420 Steps" as if from a real device
                              '${w.name} • Simulated HR ${w.liveHeartRate.toInt()} BPM & ${w.dailySteps} Steps',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: _p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.battery_charging_full,
                            size: 14,
                            color: Colors.green,
                          ),
                          const SizedBox(width: 4),
                          UiText(
                            '${w.batteryLevel}%',
                            style: mono(11, FontWeight.bold, _p.secondary),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: _p.secondary,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        UiText(
          'MediRoutine v2.0 • Healthy Today, Happier Tomorrow',
          style: TextStyle(fontSize: 11, color: _p.secondary),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // Own Material so the tile's ink is not hidden by the ColoredBox above.
          child: Material(
            color: _p.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const Key('dev-backend-check'),
              leading: const Icon(
                Icons.dns_outlined,
                color: AppColors.cyberCyan,
              ),
              title: UiText(
                'Developer: backend check',
                style: TextStyle(color: _p.text),
              ),
              subtitle: UiText(
                'Not in the iOS app; Phase 3 test screen',
                style: TextStyle(color: _p.secondary),
              ),
              trailing: Icon(Icons.chevron_right, color: _p.secondary),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      HealthCheckScreen(api: context.read<ApiClient>()),
                ),
              ),
            ),
          ),
        ),
        // About: the logo and name at the foot of Account & Care.
        Padding(
          key: const Key('profile-about-logo'),
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 8),
          child: Column(
            children: [
              const AppLogo(size: 64),
              const SizedBox(height: 10),
              const AppWordmark(size: 18),
              const SizedBox(height: 6),
              UiText(
                'Version 1.0',
                style: TextStyle(fontSize: 12, color: _p.secondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
