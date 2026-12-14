import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/medicine.dart';

/// Icon for a [MedicineForm]. Material has no pill/capsule glyph, so `pills.fill` (tablet)
/// and `capsule.fill` (capsule) from SF Symbols are drawn here; the rest use Material icons.
class MedicineFormIcon extends StatelessWidget {
  const MedicineFormIcon({
    super.key,
    required this.form,
    required this.color,
    this.size = 20,
  });

  final MedicineForm form;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    switch (form) {
      case MedicineForm.tablet:
      case MedicineForm.capsule:
        return CustomPaint(
          size: Size.square(size),
          painter: _PillPainter(form: form, color: color),
        );
      case MedicineForm.syrup:
        return Icon(Icons.medication_liquid_rounded, size: size, color: color);
      case MedicineForm.injection:
        return Icon(Icons.vaccines_rounded, size: size, color: color);
      case MedicineForm.drops:
        return Icon(Icons.water_drop_rounded, size: size, color: color);
      case MedicineForm.inhaler:
        return Icon(Icons.air_rounded, size: size, color: color);
    }
  }
}

class _PillPainter extends CustomPainter {
  _PillPainter({required this.form, required this.color});

  final MedicineForm form;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final fill = Paint()..color = color;
    final cut = Paint()
      ..color = Colors.white
      ..strokeWidth = s * 0.07
      ..strokeCap = StrokeCap.round;

    if (form == MedicineForm.capsule) {
      // capsule.fill: one horizontal capsule.
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(s / 2, s / 2),
          width: s,
          height: s * 0.56,
        ),
        Radius.circular(s * 0.28),
      );
      canvas.drawRRect(r, fill);
      return;
    }

    // pills.fill: a diagonal two-part capsule (top-left) and a round scored tablet (bottom-right).
    canvas.save();
    canvas.translate(s * 0.36, s * 0.38);
    canvas.rotate(-math.pi / 4);
    final capsule = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: s * 0.72, height: s * 0.34),
      Radius.circular(s * 0.17),
    );
    canvas.drawRRect(capsule, fill);
    canvas.drawLine(Offset(0, -s * 0.17), Offset(0, s * 0.17), cut);
    canvas.restore();

    final c = Offset(s * 0.7, s * 0.7);
    canvas.drawCircle(c, s * 0.27, Paint()..color = Colors.white);
    canvas.drawCircle(c, s * 0.22, fill);
    canvas.drawLine(c.translate(-s * 0.15, 0), c.translate(s * 0.15, 0), cut);
  }

  @override
  bool shouldRepaint(_PillPainter old) =>
      old.color != color || old.form != form;
}
