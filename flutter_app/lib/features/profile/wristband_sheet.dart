import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/motion.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/wristband.dart';
import '../../store/app_store.dart';

Future<void> showWristbandSheet(BuildContext context) =>
    showIosSheet<void>(context, (_) => const WristbandSheet());

const _watchBlue = Color(0xFF0E7DF8);
const _watchCyan = Color(0xFF2DD4FF);

/// `SmartWristbandConnectionView` (Views/SmartWristbandConnectionView.swift).
///
/// ⚕️ Simulated, as in Swift: no Bluetooth, WatchConnectivity or HealthKit. Wording that claimed
/// real sensing ("HealthKit & Optical HR", "Resting Normal", "Optimal 98%+", "instantly broadcasts
/// emergency SOS") is replaced with plain "Simulated" labels, and a sync only changes the demo
/// numbers; it does not add anything to your vitals history.
class WristbandSheet extends StatefulWidget {
  const WristbandSheet({super.key});

  @override
  State<WristbandSheet> createState() => _WristbandSheetState();
}

class _WristbandSheetState extends State<WristbandSheet>
    with SingleTickerProviderStateMixin {
  late final _radar = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_radar.isAnimating && Motion.of(context)) {
      _radar.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _radar.dispose();
    super.dispose();
  }

  Future<void> _confirmDisconnect(AppStore store) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: UiText('Disconnect ${store.connectedWristband.name}?'),
        content: const UiText(
          'This is a simulated device. Disconnecting only changes its status inside the app.',
        ),
        actions: [
          TextButton(
            key: const Key('wb-disconnect-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: const UiText('Cancel'),
          ),
          TextButton(
            key: const Key('wb-disconnect-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const UiText(
              'Disconnect',
              style: TextStyle(color: AppColors.primaryRed),
            ),
          ),
        ],
      ),
    );
    if (yes == true) store.disconnectWristband();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final w = store.connectedWristband;
    final p = Palette.of(context);
    return IosSheetScaffold(
      title: 'Wearables (demo)',
      leading: SheetPillButton(
        key: const Key('wb-done'),
        label: 'Done',
        color: AppColors.primaryRed,
        weight: FontWeight.w600,
        onTap: () {
          Haptics.light();
          Navigator.of(context).pop();
        },
      ),
      trailing: GestureDetector(
        key: const Key('wb-sync-top'),
        onTap: store.isWristbandSyncing || !w.isConnected
            ? null
            : store.syncWristbandTelemetryNow,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(100),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Opacity(
            opacity: store.isWristbandSyncing || !w.isConnected ? 0.4 : 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (store.isWristbandSyncing)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(Icons.sync, size: 16, color: AppColors.cyberCyan),
                const SizedBox(width: 4),
                UiText(
                  store.isWristbandSyncing ? 'Simulating...' : 'Simulate',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.cyberCyan,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: [
          _banner(),
          const SizedBox(height: 14),
          _hero(store, w, p),
          const SizedBox(height: 18),
          _telemetry(w, p),
          const SizedBox(height: 18),
          _automations(store, w, p),
          const SizedBox(height: 18),
          _nearby(store, p),
        ],
      ),
    );
  }

  Widget _banner() => Container(
    key: const Key('wb-simulated'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.alertOrange.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Row(
      children: [
        Icon(Icons.science_outlined, size: 16, color: AppColors.alertOrange),
        SizedBox(width: 8),
        Expanded(
          child: UiText(
            'SIMULATED: no real watch or band is connected. All numbers on this screen are demo data.',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.alertOrange,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _pill(Palette p, {required Widget child, Color? color}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color ?? p.secondary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(100),
    ),
    child: child,
  );

  Widget _hero(AppStore store, SmartWristbandDevice w, Palette p) {
    final connectedColor = w.isConnected ? AppColors.neonGreen : Colors.red;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: liquidGlassDecoration(
        radius: 22,
        elevation: 4,
        dark: p.isDark,
      ),
      child: Column(
        children: [
          SizedBox(
            height: 150,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (w.isConnected)
                  for (var ring = 1; ring <= 3; ring++)
                    AnimatedBuilder(
                      animation: _radar,
                      builder: (_, _) {
                        final t = Curves.easeInOut.transform(_radar.value);
                        return Transform.scale(
                          scale: 0.94 + 0.14 * t,
                          child: Container(
                            width: 90.0 + ring * 32,
                            height: 90.0 + ring * 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _watchCyan.withValues(
                                  alpha: 0.35 / ring,
                                ),
                                width: 1.5,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        _watchCyan,
                        Color(0xFF0E6EF0),
                        Color(0xFF03237D),
                      ],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.85),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _watchBlue.withValues(alpha: 0.35),
                        blurRadius: 12,
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 8,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.watch, size: 46, color: Colors.white),
                ),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: UiText(
                  w.name,
                  key: const Key('wb-name'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: p.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          UiText(
            '${w.brand} • ${w.model}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: p.secondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              _pill(
                p,
                color: connectedColor.withValues(alpha: 0.12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: connectedColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                    UiText(
                      w.isConnected ? 'Demo: Connected' : 'Disconnected',
                      key: const Key('wb-status'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: connectedColor,
                      ),
                    ),
                  ],
                ),
              ),
              _pill(
                p,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      w.batteryLevel > 20
                          ? Icons.battery_charging_full
                          : Icons.battery_2_bar,
                      size: 13,
                      color: w.batteryLevel > 20
                          ? Colors.green
                          : AppColors.alertOrange,
                    ),
                    const SizedBox(width: 4),
                    UiText(
                      '${w.batteryLevel}%',
                      style: mono(11, FontWeight.bold, p.text),
                    ),
                  ],
                ),
              ),
              _pill(
                p,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.settings_input_antenna,
                      size: 12,
                      color: AppColors.cyberCyan,
                    ),
                    const SizedBox(width: 4),
                    UiText(
                      '${w.rssi} dBm',
                      style: mono(11, FontWeight.w600, p.secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: const Key('wb-sync'),
                    onTap: !w.isConnected
                        ? store.connectDefaultWristband
                        : store.isWristbandSyncing
                        ? null
                        : store.syncWristbandTelemetryNow,
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: const LinearGradient(
                          colors: [_watchBlue, Color(0xFF0241CD)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: _watchBlue.withValues(alpha: 0.35),
                            blurRadius: 6,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (store.isWristbandSyncing)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            else
                              Icon(
                                w.isConnected ? Icons.sync : Icons.watch,
                                size: 16,
                                color: Colors.white,
                              ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: UiText(
                                  !w.isConnected
                                      ? 'Connect (demo)'
                                      : store.isWristbandSyncing
                                      ? 'Simulating...'
                                      : 'Simulate Sync',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (w.isConnected) ...[
                  const SizedBox(width: 12),
                  GestureDetector(
                    key: const Key('wb-disconnect'),
                    onTap: () => _confirmDisconnect(store),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: const UiText(
                        'Disconnect',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.red,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _telemetry(SmartWristbandDevice w, Palette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: UiText(
              'Simulated Wearable Telemetry',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: p.text,
              ),
            ),
          ),
          const UiText(
            'Demo data',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.alertOrange,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.7,
        children: [
          _Tile(
            title: 'Heart Rate',
            value: '${w.liveHeartRate.toInt()}',
            unit: 'BPM',
            icon: Icons.favorite,
            color: AppColors.primaryRed,
          ),
          _Tile(
            title: 'Blood Oxygen',
            value: w.liveSpO2.toStringAsFixed(1),
            unit: '%',
            icon: Icons.air,
            color: AppColors.cyberCyan,
          ),
          _Tile(
            title: 'Skin Temp',
            value: w.liveTemperature.toStringAsFixed(1),
            unit: '°C',
            icon: Icons.thermostat,
            color: Colors.orange,
          ),
          _Tile(
            title: 'Pedometer',
            value: '${w.dailySteps}',
            unit: 'Steps',
            icon: Icons.directions_walk,
            color: AppColors.neonGreen,
            status: '${w.activeCalories} kcal',
          ),
        ],
      ),
    ],
  );

  Widget _toggleRow(
    Palette p, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required Key key,
  }) => Row(
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.15),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UiText(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
            const SizedBox(height: 2),
            UiText(
              subtitle,
              style: TextStyle(fontSize: 11, color: p.secondary),
            ),
          ],
        ),
      ),
      CupertinoSwitch(
        key: key,
        value: value,
        activeTrackColor: color,
        onChanged: onChanged,
      ),
    ],
  );

  Widget _automations(AppStore store, SmartWristbandDevice w, Palette p) {
    final divider = Divider(
      height: 24,
      color: p.secondary.withValues(alpha: 0.25),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UiText(
          'Wearable Settings (demo)',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: p.text,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: liquidGlassDecoration(
            radius: 18,
            elevation: 3,
            dark: p.isDark,
          ),
          child: Column(
            children: [
              _toggleRow(
                p,
                key: const Key('wb-vibrate'),
                icon: Icons.notifications_active,
                color: AppColors.primaryRed,
                title: w.isAppleWatch
                    ? 'Apple Watch Taptic Dose Alarms'
                    : 'Tactile Dose Buzz Alarms',
                subtitle: 'Setting only: this app does not send alerts to a watch yet',
                value: w.isVibrateOnMedicineEnabled,
                onChanged: (v) => store.updateWristband(
                  (d) => d.isVibrateOnMedicineEnabled = v,
                ),
              ),
              divider,
              _toggleRow(
                p,
                key: const Key('wb-fall'),
                icon: Icons.personal_injury,
                color: Colors.orange,
                title: w.isAppleWatch
                    ? 'watchOS Fall Detection'
                    : 'Fall Detection',
                subtitle:
                    'Setting only: falls are not detected and no SOS is sent',
                value: w.isFallDetectionEnabled,
                onChanged: (v) =>
                    store.updateWristband((d) => d.isFallDetectionEnabled = v),
              ),
              divider,
              _toggleRow(
                p,
                key: const Key('wb-continuous'),
                icon: Icons.monitor_heart,
                color: AppColors.quantumPurple,
                title: w.isAppleWatch
                    ? 'Apple Watch Heart Rhythm Log'
                    : 'Continuous Heart Rhythm Log',
                subtitle: 'Setting only: no heart rhythm is monitored',
                value: w.isContinuousTelemetryEnabled,
                onChanged: (v) => store.updateWristband(
                  (d) => d.isContinuousTelemetryEnabled = v,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _nearby(AppStore store, Palette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      UiText(
        'Other Wearables & Devices',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: p.text,
        ),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: liquidGlassDecoration(
          radius: 18,
          elevation: 3,
          dark: p.isDark,
        ),
        child: Column(
          children: [
            for (final (i, d) in store.availableWristbands.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.02),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: d.isAppleWatch
                            ? AppColors.cyberCyan.withValues(alpha: 0.15)
                            : p.secondary.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        d.isAppleWatch ? Icons.watch : Icons.monitor_heart,
                        size: 18,
                        color: d.isAppleWatch
                            ? AppColors.cyberCyan
                            : p.secondary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          UiText(
                            '${d.brand} • ${d.batteryLevel}% Battery',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: p.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      key: Key('wb-connect-${d.id}'),
                      onTap: () => store.connectWristband(d),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(100),
                          gradient: LinearGradient(
                            colors: d.isAppleWatch
                                ? const [_watchBlue, Color(0xFF0241CD)]
                                : const [
                                    AppColors.primaryRed,
                                    AppColors.quantumPurple,
                                  ],
                          ),
                        ),
                        child: UiText(
                          d.isAppleWatch ? 'Connect Watch' : 'Connect',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

/// `TelemetrySensorTile` (SmartWristbandConnectionView.swift:518-542). The status text is "Simulated"
/// instead of claims like "Optimal 98%+".
class _Tile extends StatelessWidget {
  const _Tile({
    required this.title,
    required this.value,
    required this.unit,
    required this.icon,
    required this.color,
    this.status = 'Simulated',
  });

  final String title;
  final String value;
  final String unit;
  final IconData icon;
  final Color color;
  final String status;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: liquidGlassDecoration(
        radius: 16,
        elevation: 3,
        dark: p.isDark,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.15),
                ),
                child: Icon(icon, size: 13, color: color),
              ),
              const Spacer(),
              Flexible(
                child: UiText(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: UiText(
                    value,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              UiText(
                unit,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.secondary,
                ),
              ),
            ],
          ),
          UiText(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: p.secondary,
            ),
          ),
        ],
      ),
    );
  }
}
