import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../models/vital.dart';

/// Colour for a vital's status chip. Swift always paints the chip green (`DynamicVitalCard`,
/// HealthTrackerView.swift:346-354), even for "High" or "Fever"; here out-of-range labels are amber
/// or red so the colour does not contradict the word.
Color vitalStatusColor(String status) => switch (status) {
  'High' || 'Fever' => AppColors.primaryRed,
  'Low' || 'Elevated' || 'Borderline' || 'Short' => AppColors.alertOrange,
  _ => AppColors.neonGreen,
};

/// `DynamicVitalCard` (HealthTrackerView.swift:323-382).
class DynamicVitalCard extends StatelessWidget {
  const DynamicVitalCard({
    super.key,
    required this.type,
    required this.valueText,
    required this.unit,
    required this.status,
    required this.isSelected,
    required this.onSelect,
  });

  final VitalType type;
  final String? valueText;
  final String unit;
  final String? status;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final status = this.status;
    final statusColor = status == null ? p.secondary : vitalStatusColor(status);
    return GestureDetector(
      onTap: onSelect,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: liquidGlassDecoration(
          radius: 20,
          elevation: 6,
          dark: p.isDark,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: type.color.withValues(alpha: p.isDark ? 0.25 : 0.14),
                  ),
                  child: Icon(type.icon, size: 20, color: type.color),
                ),
                const Spacer(),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: UiText(
                        status ?? 'No reading',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            UiText(
              type.value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: p.secondary,
              ),
            ),
            const SizedBox(height: 3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: UiText(
                      valueText ?? '—',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                  ),
                ),
                if (valueText != null) ...[
                  const SizedBox(width: 4),
                  UiText(
                    unit,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: p.secondary,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// `DynamicSplineChart` (HealthTrackerView.swift:385-479): three hairlines, a gradient area, a
/// smoothed 3.5 pt curve and a white dot per record. The x axis is evenly spaced; values are
/// scaled between min-5 and max+5.
class DynamicSplineChart extends StatelessWidget {
  const DynamicSplineChart({
    super.key,
    required this.records,
    required this.vitalType,
  });

  final List<VitalRecord> records;
  final VitalType vitalType;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return CustomPaint(
      painter: SplineChartPainter(
        values: [for (final r in records) r.value],
        color: vitalType.color,
        gridColor: p.secondary,
      ),
      size: Size.infinite,
    );
  }
}

class SplineChartPainter extends CustomPainter {
  SplineChartPainter({
    required this.values,
    required this.color,
    required this.gridColor,
  });

  final List<double> values;
  final Color color;
  final Color gridColor;

  /// Points of the chart in canvas coordinates (testable without painting).
  static List<Offset> points(List<double> values, Size size) {
    final count = values.length < 2 ? 2 : values.length;
    final stepX = size.width / (count - 1);
    final minVal =
        (values.isEmpty ? 60.0 : values.reduce((a, b) => a < b ? a : b)) - 5;
    final maxVal =
        (values.isEmpty ? 100.0 : values.reduce((a, b) => a > b ? a : b)) + 5;
    final range = (maxVal - minVal) < 1 ? 1.0 : maxVal - minVal;
    return [
      for (final (i, v) in values.indexed)
        Offset(i * stepX, size.height - ((v - minVal) / range * size.height)),
    ];
  }

  Path _curve(List<Offset> pts) {
    final path = Path();
    for (final (i, pt) in pts.indexed) {
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        final prev = pts[i - 1];
        final midX = (prev.dx + pt.dx) / 2;
        path.cubicTo(midX, prev.dy, midX, pt.dy, pt.dx, pt.dy);
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final pts = points(values, size);

    final grid = Paint()
      ..color = gridColor.withValues(alpha: 0.15)
      ..strokeWidth = 1;
    for (final y in [0.5, h / 2, h - 0.5]) {
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    if (pts.isEmpty) return;

    final count = values.length < 2 ? 2 : values.length;
    final stepX = w / (count - 1);
    final area = _curve(pts)
      ..lineTo((count - 1) * stepX, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.3), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      _curve(pts),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(colors: [color, color.withValues(alpha: 0.8)])
            .createShader(Offset.zero & size),
    );

    for (final pt in pts) {
      canvas.drawCircle(
        pt,
        5,
        Paint()
          ..color = color.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
      canvas.drawCircle(pt, 4, Paint()..color = Colors.white);
      canvas.drawCircle(
        pt,
        2.75,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(SplineChartPainter old) =>
      old.color != color ||
      old.gridColor != gridColor ||
      !_same(old.values, values);

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
