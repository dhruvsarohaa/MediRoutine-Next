import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The MediRoutine logo, drawn in code from the owner's artwork: a frosted glass tile, a glossy red
/// heart with a raised heartbeat line, and a navy glass clock badge (reminders).
///
/// [ecg] (0-1) draws the heartbeat line from left to right, [beat] (0-1) scales the heart for a
/// single heartbeat, [clock] (0-1) turns the minute hand once. All at 1 = the still logo.
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 96,
    this.ecg = 1,
    this.beat = 0,
    this.clock = 1,
    this.tile = true,
    this.shadow = true,
  });

  final double size;
  final double ecg;
  final double beat;
  final double clock;

  /// Draw the glass tile (false: heart and clock only, e.g. Android adaptive icon foreground).
  final bool tile;
  final bool shadow;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(size),
      painter: LogoPainter(
        ecg: ecg,
        beat: beat,
        clock: clock,
        tile: tile,
        shadow: shadow,
      ),
    ),
  );
}

/// "MediRoutine" with "Smart Reminders" under it, colored like the logo.
class AppWordmark extends StatelessWidget {
  const AppWordmark({super.key, this.size = 30, this.tagline = true});

  final double size;
  final bool tagline;

  static const navy = Color(0xFF1E2A55);
  static const red = Color(0xFFE0213F);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Medi',
                style: TextStyle(color: dark ? Colors.white : navy),
              ),
              const TextSpan(
                text: 'Routine',
                style: TextStyle(color: red),
              ),
            ],
          ),
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        if (tagline) ...[
          SizedBox(height: size * 0.12),
          UiText(
            'Smart Reminders',
            style: TextStyle(
              fontSize: size * 0.5,
              fontWeight: FontWeight.w600,
              color: dark ? const Color(0xFFB8BCC8) : const Color(0xFF3A4466),
            ),
          ),
        ],
      ],
    );
  }
}

class LogoPainter extends CustomPainter {
  const LogoPainter({
    this.ecg = 1,
    this.beat = 0,
    this.clock = 1,
    this.tile = true,
    this.shadow = true,
  });

  final double ecg;
  final double beat;
  final double clock;
  final bool tile;
  final bool shadow;

  static const _redLight = Color(0xFFFF5D74);
  static const _red = Color(0xFFE5243F);
  static const _redDeep = Color(0xFFA3132C);
  static const _navy = Color(0xFF1E2A55);
  static const _navyDeep = Color(0xFF111A3A);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    if (tile) _tile(canvas, s);

    // Without the tile (adaptive icon foreground) the art sits in the 66% safe zone.
    canvas.save();
    if (!tile) {
      canvas.translate(s * 0.17, s * 0.17);
      canvas.scale(0.66);
    }
    final pulse = 1 + 0.07 * math.sin(beat.clamp(0, 1) * math.pi);
    final heartRect = Rect.fromLTWH(s * 0.14, s * 0.2, s * 0.66, s * 0.6);
    canvas.save();
    canvas.translate(heartRect.center.dx, heartRect.center.dy);
    canvas.scale(pulse);
    canvas.translate(-heartRect.center.dx, -heartRect.center.dy);
    _heart(canvas, heartRect, s);
    _ecg(canvas, s);
    canvas.restore();
    _clock(canvas, Offset(s * 0.7, s * 0.68), s * 0.155, s);
    canvas.restore();
  }

  void _tile(Canvas canvas, double s) {
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.04, s * 0.04, s * 0.92, s * 0.92),
      Radius.circular(s * 0.21),
    );
    if (shadow) {
      canvas.drawRRect(
        r.shift(Offset(0, s * 0.025)),
        Paint()
          ..color = const Color(0xFF1E2A55).withValues(alpha: 0.16)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.035),
      );
    }
    // Frosted glass: bright top left, cooler bottom right.
    canvas.drawRRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFFFF), Color(0xFFF1F2F8), Color(0xFFE3E6F0)],
          stops: [0, 0.55, 1],
        ).createShader(r.outerRect),
    );
    // Soft light pooled in the upper half, like light through glass.
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawCircle(
      Offset(s * 0.3, s * 0.18),
      s * 0.55,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Colors.white.withValues(alpha: 0.9),
                Colors.white.withValues(alpha: 0),
              ],
            ).createShader(
              Rect.fromCircle(
                center: Offset(s * 0.3, s * 0.18),
                radius: s * 0.55,
              ),
            ),
    );
    canvas.restore();
    // Rim: bright top edge, faint bottom edge.
    canvas.drawRRect(
      r.deflate(s * 0.004),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.008
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white,
            const Color(0xFFC9CEDD).withValues(alpha: 0.7),
          ],
        ).createShader(r.outerRect),
    );
  }

  Path _heartPath(Rect b) {
    double x(double v) => b.left + v * b.width;
    double y(double v) => b.top + v * b.height;
    return Path()
      ..moveTo(x(0.5), y(0.97))
      ..cubicTo(x(0.2), y(0.76), x(0), y(0.54), x(0), y(0.31))
      ..cubicTo(x(0), y(0.12), x(0.14), y(0), x(0.29), y(0))
      ..cubicTo(x(0.39), y(0), x(0.46), y(0.06), x(0.5), y(0.16))
      ..cubicTo(x(0.54), y(0.06), x(0.61), y(0), x(0.71), y(0))
      ..cubicTo(x(0.86), y(0), x(1), y(0.12), x(1), y(0.31))
      ..cubicTo(x(1), y(0.54), x(0.8), y(0.76), x(0.5), y(0.97))
      ..close();
  }

  void _heart(Canvas canvas, Rect b, double s) {
    final heart = _heartPath(b);
    if (shadow) {
      canvas.drawPath(
        heart.shift(Offset(s * 0.01, s * 0.03)),
        Paint()
          ..color = _redDeep.withValues(alpha: 0.35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.03),
      );
    }
    // Body: lit from the top left.
    canvas.drawPath(
      heart,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.45, -0.55),
          radius: 1.15,
          colors: const [_redLight, _red, _redDeep],
          stops: const [0, 0.5, 1],
        ).createShader(b),
    );
    canvas.save();
    canvas.clipPath(heart);
    // Rounded volume: darker toward the lower right edge.
    canvas.drawPath(
      heart,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.05
        ..color = _redDeep.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.025),
    );
    // Gloss on the left lobe.
    final gloss = Rect.fromLTWH(
      b.left + b.width * 0.08,
      b.top + b.height * 0.06,
      b.width * 0.34,
      b.height * 0.24,
    );
    canvas.drawOval(
      gloss,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.75),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(gloss),
    );
    // A smaller gloss on the right lobe.
    final gloss2 = Rect.fromLTWH(
      b.left + b.width * 0.6,
      b.top + b.height * 0.07,
      b.width * 0.2,
      b.height * 0.12,
    );
    canvas.drawOval(
      gloss2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.45),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(gloss2),
    );
    canvas.restore();
  }

  void _ecg(Canvas canvas, double s) {
    if (ecg <= 0) return;
    double x(double v) => v * s;
    final yb = s * 0.47;
    final line = Path()
      ..moveTo(x(0.1), yb)
      ..lineTo(x(0.3), yb)
      ..lineTo(x(0.34), yb - s * 0.04)
      ..lineTo(x(0.38), yb + s * 0.02)
      ..lineTo(x(0.43), yb - s * 0.2)
      ..lineTo(x(0.49), yb + s * 0.13)
      ..lineTo(x(0.54), yb - s * 0.08)
      ..lineTo(x(0.58), yb)
      ..lineTo(x(0.88), yb);
    var drawn = line;
    if (ecg < 1) {
      final metric = line.computeMetrics().first;
      drawn = metric.extractPath(0, metric.length * ecg.clamp(0, 1));
    }
    final stroke = s * 0.03;
    if (shadow) {
      canvas.drawPath(
        drawn.shift(Offset(0, s * 0.012)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _redDeep.withValues(alpha: 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.008),
      );
    }
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );
  }

  void _clock(Canvas canvas, Offset c, double r, double s) {
    if (shadow) {
      canvas.drawCircle(
        c.translate(0, s * 0.02),
        r,
        Paint()
          ..color = _navyDeep.withValues(alpha: 0.35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.025),
      );
    }
    final outer = Rect.fromCircle(center: c, radius: r);
    // Navy bezel.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A4B85), _navy, _navyDeep],
        ).createShader(outer),
    );
    // White glass face.
    final faceR = r * 0.78;
    canvas.drawCircle(
      c,
      faceR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          colors: [Colors.white, Color(0xFFE7EAF3)],
        ).createShader(Rect.fromCircle(center: c, radius: faceR)),
    );
    // Hour ticks.
    final tick = Paint()
      ..color = _navy.withValues(alpha: 0.5)
      ..strokeWidth = s * 0.006
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i += 3) {
      final a = i / 12 * 2 * math.pi;
      final dir = Offset(math.sin(a), -math.cos(a));
      canvas.drawLine(c + dir * faceR * 0.74, c + dir * faceR * 0.88, tick);
    }
    // Hands: hour at about 4, minute turning with [clock].
    final hand = Paint()
      ..color = _navy
      ..strokeCap = StrokeCap.round;
    final hourA = 2 * math.pi * (4 / 12);
    final minA = 2 * math.pi * (clock.clamp(0, 1) * 1 + 0.0);
    canvas.drawLine(
      c,
      c + Offset(math.sin(hourA), -math.cos(hourA)) * faceR * 0.42,
      hand..strokeWidth = s * 0.02,
    );
    canvas.drawLine(
      c,
      c + Offset(math.sin(minA), -math.cos(minA)) * faceR * 0.62,
      hand..strokeWidth = s * 0.015,
    );
    canvas.drawCircle(c, s * 0.012, Paint()..color = _navy);
    // Glass highlight on the bezel.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.9),
      math.pi * 1.05,
      math.pi * 0.55,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.008
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.5),
    );
  }

  @override
  bool shouldRepaint(LogoPainter old) =>
      old.ecg != ecg ||
      old.beat != beat ||
      old.clock != clock ||
      old.tile != tile ||
      old.shadow != shadow;
}
