import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ecg_heartbeat.dart';
import '../../core/theme/motion.dart';
import '../../models/vital.dart';
import '../../store/app_store.dart';

/// `HomeLiveHeartbeatCard` (Views/HomeDashboardView.swift:896-1074): beating heart with ripple,
/// BPM from the latest heart-rate vital, ECG viewport, "Scan" pill; tap → Profile (tab 6).
class HeartbeatCard extends StatefulWidget {
  const HeartbeatCard({super.key, required this.onScan});

  final VoidCallback onScan;

  @override
  State<HeartbeatCard> createState() => _HeartbeatCardState();
}

class _HeartbeatCardState extends State<HeartbeatCard>
    with SingleTickerProviderStateMixin {
  AnimationController? _beat;
  bool _tapPulse = false;
  Timer? _syncTimer;
  double? _beatBpm;

  /// `startCardiacCycle` (:1050-1072): one beat every max(60/bpm, 0.75) s — quick spring up to
  /// 1.18 with a ripple, relaxing after 0.2 s.
  void _ensureBeat(double? bpm, bool animate) {
    if (bpm == null || !animate) {
      _beat?.stop();
      return;
    }
    if (_beatBpm == bpm && (_beat?.isAnimating ?? false)) return;
    _beatBpm = bpm;
    final interval = math.max(60.0 / math.max(bpm, 1), 0.75);
    final duration = Duration(milliseconds: (interval * 1000).round());
    (_beat ??= AnimationController(vsync: this))
      ..duration = duration
      ..repeat();
  }

  void _tactilePulse() {
    // triggerTactilePulse (:1033-1048)
    Haptics.light();
    setState(() {
      _tapPulse = true;
    });
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _tapPulse = false);
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _beat?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The card only depends on the latest heart rate.
    final bpm = context.select<AppStore, double?>((store) {
      final value = store.loggedVitals(VitalType.heartRate).firstOrNull?.value;
      return value != null && value.isFinite && value > 0 ? value : null;
    });
    final store = context.read<AppStore>();
    final p = Palette.of(context);
    final animate = Motion.of(context);
    _ensureBeat(bpm, animate);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GestureDetector(
        key: const Key('home-heartbeat'),
        onTap: () {
          _tactilePulse();
          store.selectedTab = 6;
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: liquidGlassDecoration(
            radius: 14,
            accent: AppColors.primaryRed.withValues(alpha: 0.4),
            elevation: 3,
            dark: p.isDark,
          ),
          child: Row(
            children: [
              // 1. Heart with halo and ripple
              GestureDetector(
                onTap: _tactilePulse,
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: AnimatedBuilder(
                    animation: _beat ?? const AlwaysStoppedAnimation(0.0),
                    builder: (context, _) {
                      final t = bpm == null ? 0.0 : _beat?.value ?? 0.0;
                      // up in ~0.16 s, relax from 0.2 s over 0.25 s (relative to a 0.83 s beat)
                      final up = (t / 0.2).clamp(0.0, 1.0);
                      final down = ((t - 0.24) / 0.3).clamp(0.0, 1.0);
                      final beatScale = 1 + 0.18 * (up - down);
                      final scale = _tapPulse ? 1.28 : beatScale;
                      final ripple = 1 + 0.45 * up * (1 - down);
                      final rippleOpacity = 0.55 * (1 - up) + 0.55 * down;
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Transform.scale(
                            scale: ripple,
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.primaryRed.withValues(
                                    alpha: rippleOpacity,
                                  ),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          Transform.scale(
                            scale: scale,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [
                                    AppColors.primaryRed.withValues(
                                      alpha: 0.35,
                                    ),
                                    AppColors.primaryRed.withValues(
                                      alpha: 0.08,
                                    ),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                              child: const Icon(
                                Icons.favorite,
                                size: 17,
                                color: AppColors.primaryRed,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 9),
              // 2. Readout
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          UiText(
                            bpm == null ? 'No reading' : '${bpm.toInt()}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: p.text,
                            ),
                          ),
                          if (bpm != null) ...[
                            const SizedBox(width: 3),
                            Text(
                              'BPM',
                              style: mono(
                                10,
                                FontWeight.bold,
                                AppColors.primaryRed,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    UiText(
                      'Heart Rate',
                      style: TextStyle(fontSize: 11, color: p.secondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              // 3. ECG viewport
              if (bpm == null)
                const Spacer()
              else
                Expanded(
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: p.isDark
                          ? Colors.black.withValues(alpha: 0.35)
                          : const Color(0xFFF0F3FA),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.primaryRed.withValues(alpha: 0.18),
                        width: 0.8,
                      ),
                    ),
                    child: EcgHeartbeat(
                      lineWidth: 1.8,
                      height: 24,
                      bpm: bpm,
                      showGrid: true,
                      animate: animate,
                    ),
                  ),
                ),
              const SizedBox(width: 9),
              // 4. Scan pill
              GestureDetector(
                key: const Key('home-pulse-scan'),
                onTap: () {
                  Haptics.medium();
                  widget.onScan();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(
                      color: AppColors.primaryRed.withValues(alpha: 0.25),
                      width: 0.8,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.sensors,
                        size: 11,
                        color: AppColors.primaryRed,
                      ),
                      SizedBox(width: 3),
                      UiText(
                        'Scan',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryRed,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                size: 14,
                color: p.secondary.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
