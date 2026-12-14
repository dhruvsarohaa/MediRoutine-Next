import 'package:material_ui/material_ui.dart';

import '../core/util/dates.dart';
import 'medicine.dart';

/// `enum VitalType` (Models.swift:364-408).
enum VitalType {
  heartRate('Heart Rate', 'bpm'),
  bloodPressure('Blood Pressure', 'mmHg'),
  bloodSugar('Blood Sugar', 'mg/dL'),
  temperature('Temperature', '°C'),
  steps('Steps', 'steps'),
  sleep('Sleep', 'hrs'),
  weight('Weight', 'kg');

  const VitalType(this.value, this.unit);

  final String value;
  final String unit;

  /// Nearest Material icon to the SF Symbol in `iconName` (Models.swift:371-381).
  IconData get icon => switch (this) {
    heartRate => Icons.favorite,
    bloodPressure => Icons.speed,
    bloodSugar => Icons.water_drop,
    temperature => Icons.thermostat,
    steps => Icons.directions_walk,
    sleep => Icons.bedtime,
    weight => Icons.monitor_weight,
  };

  /// `color` (Models.swift:395-407), RGB components 0...1 as in Swift.
  Color get color => switch (this) {
    heartRate => const Color.from(alpha: 1, red: 0.98, green: 0.22, blue: 0.38),
    bloodPressure => const Color.from(
      alpha: 1,
      red: 0.88,
      green: 0.18,
      blue: 0.42,
    ),
    bloodSugar => const Color.from(
      alpha: 1,
      red: 0.05,
      green: 0.65,
      blue: 0.98,
    ),
    temperature => const Color.from(
      alpha: 1,
      red: 0.08,
      green: 0.82,
      blue: 0.48,
    ),
    steps => const Color.from(alpha: 1, red: 0.98, green: 0.58, blue: 0.12),
    sleep => const Color.from(alpha: 1, red: 0.62, green: 0.38, blue: 0.98),
    weight => const Color.from(alpha: 1, red: 0.05, green: 0.78, blue: 0.88),
  };

  static VitalType fromValue(Object? v) => VitalType.values.firstWhere(
    (e) => e.value == v,
    orElse: () => VitalType.heartRate,
  );
}

/// Swift `String(format: "%.Nf", v)`: a value that is *exactly* halfway (2.5, 0.25) rounds to
/// the even digit ("2", "0.2"), where Dart's `toStringAsFixed` rounds it up ("3", "0.3").
/// Values that only look like ties (0.35 is really 0.34999...) round normally in both.
String formatFixed(double v, int digits) {
  final plain = v.toStringAsFixed(digits);
  if (!v.isFinite || v.abs() >= 1e15 || digits > 8) return plain;
  final exact = v.abs().toStringAsFixed(20);
  final dot = exact.indexOf('.');
  final tail = exact.substring(dot + 1 + digits);
  if (!RegExp(r'^50*$').hasMatch(tail)) return plain;
  final truncated = digits == 0
      ? exact.substring(0, dot)
      : exact.substring(0, dot + 1 + digits);
  final last = int.parse(truncated[truncated.length - 1]);
  if (last.isOdd) return plain; // half-even rounds up to the even neighbour
  return v < 0 ? '-$truncated' : truncated;
}

/// `struct VitalRecord` (Models.swift:411-467). Ported now because `FamilyMember.vitals`
/// holds it; `calculateStatus` and `displayValue` come with their boundary tests in S7.
class VitalRecord {
  VitalRecord({
    String? id,
    required this.type,
    required this.value,
    this.secondaryValue,
    DateTime? date,
    this.status = 'Normal',
    this.notes = '',
    this.isDemo = false,
  }) : id = id ?? newId(),
       date = date ?? DateTime.now();

  final String id;
  VitalType type;
  double value;
  double? secondaryValue;
  DateTime date;
  String status;
  String notes;
  bool isDemo;

  /// `displayValue` (Models.swift:420-436).
  String get displayValue {
    String fixed(int d) => formatFixed(value, d);
    switch (type) {
      case VitalType.bloodPressure:
        return secondaryValue != null
            ? '${value.toInt()}/${secondaryValue!.toInt()}'
            : '${value.toInt()}';
      case VitalType.temperature:
      case VitalType.sleep:
        return fixed(1);
      case VitalType.heartRate:
      case VitalType.steps:
        return '${value.toInt()}';
      case VitalType.bloodSugar:
      case VitalType.weight:
        return fixed(0);
    }
  }

  /// `calculateStatus` (Models.swift:438-466), ported branch by branch. These are simple range
  /// labels from the original app, not clinical advice or a diagnosis.
  static String calculateStatus({
    required VitalType type,
    required double value,
    double? secondary,
  }) {
    switch (type) {
      case VitalType.heartRate:
        if (value < 60) return 'Low';
        if (value <= 100) return 'Normal';
        return 'Elevated';
      case VitalType.bloodPressure:
        final sys = value;
        final dia = secondary ?? 80;
        if (sys < 120 && dia < 80) return 'Optimal';
        if (sys <= 129 && dia < 80) return 'Elevated';
        return 'High';
      case VitalType.bloodSugar:
        if (value < 70) return 'Low';
        if (value <= 110) return 'Normal';
        if (value <= 140) return 'Borderline';
        return 'High';
      case VitalType.temperature:
        if (value < 36.0) return 'Low';
        if (value <= 37.3) return 'Normal';
        return 'Fever';
      case VitalType.steps:
        return value >= 8000 ? 'Goal Met' : 'Active';
      case VitalType.sleep:
        return value >= 7.0 ? 'Restful' : 'Short';
      case VitalType.weight:
        return 'Logged';
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.value,
    'value': value,
    'secondaryValue': secondaryValue,
    'date': date.toIso8601String(),
    'status': status,
    'notes': notes,
    if (isDemo) 'isDemo': true,
  };

  factory VitalRecord.fromJson(Map<String, dynamic> j) => VitalRecord(
    id: j['id'] as String,
    type: VitalType.fromValue(j['type']),
    value: (j['value'] as num).toDouble(),
    secondaryValue: (j['secondaryValue'] as num?)?.toDouble(),
    date: parseDate(j['date']),
    status: j['status'] as String,
    notes: j['notes'] as String,
    isDemo: j['isDemo'] == true,
  );
}
