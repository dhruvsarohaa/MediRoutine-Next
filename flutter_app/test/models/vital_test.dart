import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/features/profile/vital_widgets.dart';
import 'package:mediroutine/models/vital.dart';

String status(VitalType t, double v, [double? s]) =>
    VitalRecord.calculateStatus(type: t, value: v, secondary: s);

/// Every branch and boundary of `VitalRecord.calculateStatus` (Models.swift:438-466).
void main() {
  test('heart rate: <60 Low, 60...100 Normal, >100 Elevated', () {
    expect(status(VitalType.heartRate, 59), 'Low');
    expect(status(VitalType.heartRate, 59.99), 'Low');
    expect(status(VitalType.heartRate, 60), 'Normal');
    expect(status(VitalType.heartRate, 100), 'Normal');
    expect(status(VitalType.heartRate, 100.01), 'Elevated');
  });

  test('blood pressure: systolic and diastolic together', () {
    expect(status(VitalType.bloodPressure, 119, 79), 'Optimal');
    expect(status(VitalType.bloodPressure, 120, 79), 'Elevated');
    expect(status(VitalType.bloodPressure, 129, 79), 'Elevated');
    expect(status(VitalType.bloodPressure, 130, 79), 'High');
    expect(status(VitalType.bloodPressure, 119, 80), 'High');
    expect(status(VitalType.bloodPressure, 110, 90), 'High');
    expect(status(VitalType.bloodPressure, 118, 76), 'Optimal'); // seed reading
  });

  test('blood pressure without a diastolic number assumes 80 (so is never Optimal)', () {
    expect(status(VitalType.bloodPressure, 100), 'High');
    expect(status(VitalType.bloodPressure, 118), 'High');
  });

  test(
    'blood sugar: <70 Low, 70...110 Normal, <=140 Borderline, else High',
    () {
      expect(status(VitalType.bloodSugar, 69.9), 'Low');
      expect(status(VitalType.bloodSugar, 70), 'Normal');
      expect(status(VitalType.bloodSugar, 110), 'Normal');
      expect(status(VitalType.bloodSugar, 110.1), 'Borderline');
      expect(status(VitalType.bloodSugar, 140), 'Borderline');
      expect(status(VitalType.bloodSugar, 140.1), 'High');
    },
  );

  test('temperature: <36.0 Low, 36.0...37.3 Normal, >37.3 Fever', () {
    expect(status(VitalType.temperature, 35.9), 'Low');
    expect(status(VitalType.temperature, 36.0), 'Normal');
    expect(status(VitalType.temperature, 37.3), 'Normal');
    expect(status(VitalType.temperature, 37.31), 'Fever');
  });

  test('steps, sleep and weight', () {
    expect(status(VitalType.steps, 7999), 'Active');
    expect(status(VitalType.steps, 8000), 'Goal Met');
    expect(status(VitalType.sleep, 6.9), 'Short');
    expect(status(VitalType.sleep, 7.0), 'Restful');
    expect(status(VitalType.weight, 1), 'Logged');
    expect(status(VitalType.weight, 300), 'Logged');
  });

  test('displayValue matches the Swift format per type', () {
    String show(VitalType t, double v, [double? s]) =>
        VitalRecord(type: t, value: v, secondaryValue: s).displayValue;
    expect(show(VitalType.bloodPressure, 118, 76), '118/76');
    expect(show(VitalType.bloodPressure, 118), '118');
    expect(show(VitalType.temperature, 36.64), '36.6');
    expect(show(VitalType.heartRate, 72.9), '72'); // Int() truncates
    expect(show(VitalType.steps, 8240), '8240');
    expect(show(VitalType.bloodSugar, 92.4), '92');
    expect(show(VitalType.weight, 68), '68');
    expect(show(VitalType.sleep, 7.8), '7.8');
  });

  test(
    'formatFixed rounds exact ties to even like C printf, and others normally',
    () {
      expect(formatFixed(2.5, 0), '2');
      expect(formatFixed(3.5, 0), '4');
      expect(formatFixed(92.5, 0), '92');
      expect(formatFixed(93.5, 0), '94');
      expect(formatFixed(0.25, 1), '0.2');
      expect(formatFixed(0.75, 1), '0.8');
      expect(formatFixed(0.35, 1), '0.3'); // really 0.34999..., not a tie
      expect(formatFixed(36.6, 1), '36.6');
      expect(formatFixed(-2.5, 0), '-2');
      expect(formatFixed(7.84, 1), '7.8');
      expect(formatFixed(0, 1), '0.0');
    },
  );

  test('JSON round trip keeps type, value, secondary and status', () {
    final r = VitalRecord(
      type: VitalType.bloodPressure,
      value: 130,
      secondaryValue: 85,
      status: 'High',
      notes: 'after walk',
    );
    final back = VitalRecord.fromJson(r.toJson());
    expect(back.type, VitalType.bloodPressure);
    expect(back.value, 130);
    expect(back.secondaryValue, 85);
    expect(back.status, 'High');
    expect(back.notes, 'after walk');
  });

  test('status colours: out-of-range labels are not green', () {
    for (final s in [
      'High',
      'Fever',
      'Low',
      'Elevated',
      'Borderline',
      'Short',
    ]) {
      expect(vitalStatusColor(s), isNot(vitalStatusColor('Normal')));
    }
    for (final s in [
      'Normal',
      'Optimal',
      'Logged',
      'Goal Met',
      'Restful',
      'Active',
    ]) {
      expect(vitalStatusColor(s), vitalStatusColor('Normal'));
    }
  });

  test(
    'chart points: evenly spaced, scaled between min-5 and max+5, y flipped',
    () {
      const size = Size(100, 130);
      final pts = SplineChartPainter.points([72, 75, 70, 78, 72], size);
      expect(pts, hasLength(5));
      expect(pts.map((p) => p.dx), [0, 25, 50, 75, 100]);
      // min 70-5 = 65, max 78+5 = 83, range 18
      expect(pts[0].dy, closeTo(130 - (7 / 18 * 130), 1e-9));
      expect(pts[3].dy, closeTo(130 - (13 / 18 * 130), 1e-9));
      expect(pts[2].dy, closeTo(130 - (5 / 18 * 130), 1e-9));
    },
  );

  test(
    'chart points: one record sits at the left edge; equal values stay finite',
    () {
      expect(
        SplineChartPainter.points([80], const Size(100, 130)).single.dx,
        0,
      );
      final flat = SplineChartPainter.points([
        80,
        80,
        80,
      ], const Size(100, 130));
      expect(flat.every((p) => p.dy == flat.first.dy && p.dy.isFinite), isTrue);
    },
  );
}
