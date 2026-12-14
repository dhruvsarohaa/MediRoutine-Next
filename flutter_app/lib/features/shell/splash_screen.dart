import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/motion.dart';
import '../../core/widgets/app_logo.dart';

/// Launch screen: the logo animates in (tile settles, heartbeat line draws across, the heart beats
/// once, the clock hand turns), then the name rises in; finishes after 1.8 s like the Swift splash.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  Timer? _finish;

  @override
  void initState() {
    super.initState();
    _finish = Timer(const Duration(milliseconds: 1800), widget.onFinished);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion (and tests): show the finished logo at once.
    if (Motion.of(context)) {
      if (!_c.isAnimating && _c.value == 0) _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _finish?.cancel();
    _c.dispose();
    super.dispose();
  }

  double _phase(
    double t,
    double from,
    double to, [
    Curve curve = Curves.easeOutCubic,
  ]) => curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Same color as the native launch background, so the hand-off is seamless.
      backgroundColor: const Color(0xFFF1F2F8),
      body: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final tileIn = _phase(t, 0, 0.35);
          final ecg = _phase(t, 0.22, 0.68, Curves.easeInOut);
          final beat = _phase(t, 0.68, 0.88, Curves.linear);
          final clock = _phase(t, 0.15, 1, Curves.easeInOutCubic);
          final textIn = _phase(t, 0.5, 0.85);
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: tileIn,
                  child: Transform.scale(
                    scale: 0.86 + 0.14 * tileIn,
                    child: AppLogo(
                      size: 168,
                      ecg: ecg,
                      beat: beat,
                      clock: clock,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Opacity(
                  opacity: textIn,
                  child: Transform.translate(
                    offset: Offset(0, 12 * (1 - textIn)),
                    child: const AppWordmark(size: 32),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// SF Symbol `waveform.path.ecg`: a flat line with one QRS spike.
class EcgGlyphPainter extends CustomPainter {
  const EcgGlyphPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, h * 0.55)
      ..lineTo(w * 0.28, h * 0.55)
      ..lineTo(w * 0.36, h * 0.35)
      ..lineTo(w * 0.44, h * 0.95)
      ..lineTo(w * 0.54, h * 0.05)
      ..lineTo(w * 0.62, h * 0.7)
      ..lineTo(w * 0.7, h * 0.55)
      ..lineTo(w, h * 0.55);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(EcgGlyphPainter old) => old.color != color;
}
