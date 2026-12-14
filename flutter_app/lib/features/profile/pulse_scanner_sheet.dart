import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ecg_heartbeat.dart';
import '../../core/theme/motion.dart';
import '../../core/widgets/sheet_scaffold.dart';

Future<void> showPulseScanner(BuildContext context, {Random? random}) =>
    showIosSheet<void>(context, (_) => PulseScannerSheet(random: random));

/// `BiometricPulseScannerView` (Views/BiometricPulseScannerView.swift).
///
/// ⚕️ This is a **simulation**. The Swift screen waits 3.4 s and then shows a random 71-77 BPM
/// as a real reading ("99.4% optical confidence", "Optimal") and saves it into the vitals
/// history. No sensor is used. Per your decision this port labels it "Simulated", words the
/// result as a demo value, and never writes it to the vitals history.
class PulseScannerSheet extends StatefulWidget {
  const PulseScannerSheet({super.key, this.random});

  final Random? random;

  @override
  State<PulseScannerSheet> createState() => _PulseScannerSheetState();
}

class _PulseScannerSheetState extends State<PulseScannerSheet>
    with TickerProviderStateMixin {
  static const idleText = 'Demo animation only: no sensor is used.';

  bool _isScanning = false;
  double _progress = 0;
  int _bpm = 0;
  bool _finished = false;
  Timer? _timer;
  String _stepText = idleText;
  late final Random _random = widget.random ?? Random();

  // `.easeInOut(duration: 1.0 + i * 0.2).repeatForever(autoreverses: true)` per ring.
  late final List<AnimationController> _rings = [
    for (var i = 0; i < 3; i++)
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 1000 + i * 200),
      ),
  ];

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _rings) {
      c.dispose();
    }
    super.dispose();
  }

  void _pulse(bool on) {
    for (final c in _rings) {
      if (on && Motion.of(context)) {
        c.repeat(reverse: true);
      } else {
        c.stop();
        c.value = 0;
      }
    }
  }

  void _toggle() => _isScanning ? _reset() : _start();

  void _start() {
    setState(() {
      _isScanning = true;
      _progress = 0;
      _finished = false;
      _stepText = 'Simulating a reading... this is not a real measurement';
    });
    _pulse(true);
    Haptics.medium();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (_progress < 1.0) {
        setState(() => _progress += 0.015);
        if ((_progress * 100).toInt() % 25 == 0) Haptics.light();
      } else {
        t.cancel();
        _complete();
      }
    });
  }

  void _complete() {
    _pulse(false);
    setState(() {
      _isScanning = false;
      _finished = true;
      _bpm = 71 + _random.nextInt(7); // Int.random(in: 71...77)
      _stepText = 'Demo value only. No sensor was used and nothing was saved.';
    });
    Haptics.success();
  }

  void _reset() {
    _timer?.cancel();
    _pulse(false);
    setState(() {
      _isScanning = false;
      _finished = false;
      _progress = 0;
      _stepText = idleText;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return IosSheetScaffold(
      title: '',
      leading: SheetPillButton(
        key: const Key('pulse-close'),
        label: 'Close',
        weight: FontWeight.w600,
        onTap: () => Navigator.of(context).pop(),
      ),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                children: [
                  _header(p),
                  const Spacer(),
                  _hud(p),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: EcgHeartbeat(
                      color: _isScanning
                          ? AppColors.primaryRed
                          : p.secondary.withValues(alpha: 0.3),
                      height: 32,
                      animate: Motion.of(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 30),
                    child: UiText(
                      _stepText,
                      key: const Key('pulse-step'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: p.secondary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  _actions(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Palette p) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText(
                    'BIOMETRIC OPTICAL TELEMETRY',
                    style: mono(11, FontWeight.bold, AppColors.cyberCyan),
                  ),
                  const SizedBox(height: 4),
                  UiText(
                    'Bio-Pulse Radar',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: p.secondary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _isScanning
                          ? AppColors.neonGreen
                          : p.secondary.withValues(alpha: 0.5),
                    ),
                  ),
                  const SizedBox(width: 6),
                  UiText(
                    _isScanning ? 'SIMULATING' : 'STANDBY',
                    style: mono(
                      11,
                      FontWeight.w800,
                      _isScanning ? AppColors.neonGreen : p.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          key: const Key('pulse-simulated'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.alertOrange.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.science_outlined,
                size: 16,
                color: AppColors.alertOrange,
              ),
              SizedBox(width: 8),
              Expanded(
                child: UiText(
                  'SIMULATED: no sensor is used. Values are random demo numbers, not a medical measurement.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.alertOrange,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _hud(Palette p) => SizedBox(
    height: 280,
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (var i = 0; i < 3; i++)
          AnimatedBuilder(
            animation: _rings[i],
            builder: (_, _) {
              final t = Curves.easeInOut.transform(_rings[i].value);
              return Transform.scale(
                scale: 0.96 + (1.08 - 0.96) * t,
                child: Container(
                  width: 220.0 + i * 45,
                  height: 220.0 + i * 45,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.primaryRed.withValues(
                        alpha: _isScanning ? (3 - i) * 0.15 : 0.05,
                      ),
                      width: 2,
                    ),
                  ),
                ),
              );
            },
          ),
        SizedBox(
          width: 210,
          height: 210,
          child: CustomPaint(
            painter: _ArcPainter(
              progress: _progress.clamp(0, 1),
              track: p.secondary.withValues(alpha: 0.15),
            ),
          ),
        ),
        _center(p),
      ],
    ),
  );

  Widget _center(Palette p) {
    if (_finished) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle, size: 48, color: AppColors.neonGreen),
          const SizedBox(height: 10),
          Text(
            '$_bpm',
            key: const Key('pulse-bpm'),
            style: TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 10),
          const UiText(
            'BPM • Demo value',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.neonGreen,
            ),
          ),
        ],
      );
    }
    if (_isScanning) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _rings[0],
            builder: (_, _) => Transform.scale(
              scale: 0.9 + 0.3 * Curves.easeInOut.transform(_rings[0].value),
              child: const Icon(
                Icons.monitor_heart_outlined,
                size: 40,
                color: AppColors.primaryRed,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${(_progress * 100).toInt()}%',
            key: const Key('pulse-percent'),
            style: mono(28, FontWeight.w800, p.text),
          ),
          const SizedBox(height: 10),
          UiText(
            'Simulating...',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: p.secondary,
            ),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.fingerprint, size: 52, color: AppColors.primaryRed),
        const SizedBox(height: 10),
        UiText(
          'Touch & Scan',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: p.text,
          ),
        ),
      ],
    );
  }

  Widget _actions() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Column(
      children: [
        if (_finished)
          GestureDetector(
            key: const Key('pulse-again'),
            onTap: _reset,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: AppColors.heroRedGradient,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryRed.withValues(alpha: 0.4),
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: const UiText(
                'Run Demo Again',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          )
        else
          GestureDetector(
            key: const Key('pulse-toggle'),
            onTap: _toggle,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: _isScanning
                    ? const LinearGradient(
                        colors: [Colors.grey, Color(0xFF8E8E93)],
                      )
                    : AppColors.heroRedGradient,
                boxShadow: _isScanning
                    ? null
                    : [
                        BoxShadow(
                          color: AppColors.primaryRed.withValues(alpha: 0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _isScanning ? Icons.stop : Icons.play_arrow,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 10),
                  UiText(
                    _isScanning ? 'Cancel Demo' : 'Start Demo Scan',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({required this.progress, required this.track});

  final double progress;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.width / 2 - 4,
    );
    canvas.drawArc(
      rect,
      0,
      2 * pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..color = track,
    );
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -pi / 2,
      2 * pi * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.cyberCyan,
            AppColors.primaryRed,
            AppColors.neonGreen,
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.progress != progress || old.track != track;
}
