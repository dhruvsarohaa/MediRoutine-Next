import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// `ECGHeartbeatView` (Services/AppTheme.swift:246-417): scrolling P-Q-R-S-T trace, optional grid,
/// dashed baseline, glow layer and a lead "phosphor" dot. Redrawn at ~30 fps like the Swift
/// `TimelineView(.animation(minimumInterval: 1/30))`.
class EcgHeartbeat extends StatefulWidget {
  const EcgHeartbeat({
    super.key,
    this.color = AppColors.primaryRed,
    this.lineWidth = 2.0,
    this.height = 36,
    this.bpm = 72,
    this.showGrid = false,
    this.showGlowHead = true,
    this.animate = true,
  });

  final Color color;
  final double lineWidth;
  final double height;
  final double bpm;
  final bool showGrid;
  final bool showGlowHead;

  /// False freezes the trace (tests, reduced motion).
  final bool animate;

  /// Smooth physiological wave (AppTheme.swift:272-295).
  static double cardiacDeflection(double u) {
    var p = u % 1.0;
    if (p < 0) p += 1.0;
    double g(double a, double c, double w) =>
        a * math.exp(-math.pow((p - c) / w, 2));
    final pWave = g(0.16, 0.18, 0.038);
    final qWave = g(-0.12, 0.33, 0.014);
    final rPeak = g(0.96, 0.37, 0.016);
    final sWave = g(-0.34, 0.41, 0.017);
    final tWave = g(0.28, 0.64, 0.062);
    final baseline = 0.015 * math.sin(p * 2.0 * math.pi);
    return pWave + qWave + rPeak + sWave + tWave + baseline;
  }

  @override
  State<EcgHeartbeat> createState() => _EcgHeartbeatState();
}

class _EcgHeartbeatState extends State<EcgHeartbeat>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _elapsed = Duration.zero;
  Duration _lastPaint = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      if (d - _lastPaint >= const Duration(milliseconds: 33)) {
        _lastPaint = d;
        setState(() => _elapsed = d);
      }
    });
    if (widget.animate) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _EcgPainter(
            seconds: _elapsed.inMicroseconds / 1e6,
            color: widget.color,
            lineWidth: widget.lineWidth,
            bpm: widget.bpm,
            showGrid: widget.showGrid,
            showGlowHead: widget.showGlowHead,
          ),
        ),
      ),
    );
  }
}

class _EcgPainter extends CustomPainter {
  _EcgPainter({
    required this.seconds,
    required this.color,
    required this.lineWidth,
    required this.bpm,
    required this.showGrid,
    required this.showGlowHead,
  });

  final double seconds;
  final Color color;
  final double lineWidth;
  final double bpm;
  final bool showGrid;
  final bool showGlowHead;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final amplitude = size.height * 0.46;

    // 1. Optional telemetry grid (:308-325)
    if (showGrid) {
      final grid = Paint()
        ..color = color.withValues(alpha: 0.12)
        ..strokeWidth = 0.5;
      for (double x = 0; x <= size.width; x += 12) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      }
      for (double y = 0; y <= size.height; y += 8) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      }
    }

    // Dashed 0 mV baseline (:328-335)
    final base = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..strokeWidth = 0.75;
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawLine(
        Offset(x, midY),
        Offset(math.min(x + 4, size.width), midY),
        base,
      );
    }

    // 2. Trace (:338-360)
    final beatsPerSecond = math.max(bpm, 40.0) / 60.0;
    final cyclesVisible = math.max(size.width / 140.0, 1.2);
    final phase = seconds * beatsPerSecond;
    final path = Path();
    var head = Offset(size.width, midY);
    var first = true;
    for (double x = 0; x <= size.width; x += 3) {
      final u = (x / size.width) * cyclesVisible - phase;
      final pt = Offset(
        x,
        midY - EcgHeartbeat.cardiacDeflection(u) * amplitude,
      );
      if (first) {
        path.moveTo(pt.dx, pt.dy);
        first = false;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
      head = pt;
    }

    // Layer A: glow (:363-367)
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = lineWidth + 2.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // Layer B: gradient trace (:370-383)
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          colors: [
            color.withValues(alpha: 0.35),
            color.withValues(alpha: 0.85),
            color,
            color.withValues(alpha: 0.95),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..style = PaintingStyle.stroke
        ..strokeWidth = lineWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 3. Lead dot (:386-412)
    if (showGlowHead) {
      canvas.drawCircle(
        head,
        5,
        Paint()..color = color.withValues(alpha: 0.35),
      );
      canvas.drawCircle(head, 2, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_EcgPainter old) =>
      old.seconds != seconds ||
      old.color != color ||
      old.bpm != bpm ||
      old.showGrid != showGrid;
}
