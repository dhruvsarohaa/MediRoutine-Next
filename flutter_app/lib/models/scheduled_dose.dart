import 'package:intl/intl.dart';

import '../core/util/dates.dart';
import 'dose_recurrence.dart';
import 'medicine.dart';

/// `struct ScheduledDose` (Models.swift:139-163).
class ScheduledDose {
  ScheduledDose({
    String? id,
    required this.medicineId,
    required this.medicineName,
    required this.doseDescription,
    required this.scheduledTime,
    this.recurrence = const DoseRecurrence.daily(),
    this.isTaken = false,
    this.takenAt,
    this.assignedMemberName = 'Ayush',
    this.assignedMemberId,
    this.takenByName,
  }) : id = id ?? newId();

  final String id;
  String medicineId;
  String medicineName;
  String doseDescription;
  DateTime scheduledTime;
  final DoseRecurrence recurrence;
  bool isTaken;
  DateTime? takenAt;
  String assignedMemberName;
  String? assignedMemberId;

  /// Who tapped "taken" (the name set on that phone); shown to the family as "X took ...".
  String? takenByName;

  /// First space-separated token of [doseDescription] as an int, else [fallback] (Models.swift:150-156).
  int quantityPerDose({int fallback = 1}) {
    final parts = doseDescription.split(' ').where((p) => p.isNotEmpty);
    return parts.isEmpty ? fallback : int.tryParse(parts.first) ?? fallback;
  }

  /// "hh:mm a", e.g. "08:00 AM" (Models.swift:158-162).
  String get timeString => DateFormat('hh:mm a').format(scheduledTime);

  ScheduledDose previewOn(DateTime date) => ScheduledDose(
    id: id,
    medicineId: medicineId,
    medicineName: medicineName,
    doseDescription: doseDescription,
    scheduledTime: atTimeOn(date, scheduledTime.hour, scheduledTime.minute),
    recurrence: recurrence,
    assignedMemberName: assignedMemberName,
    assignedMemberId: assignedMemberId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'medicineId': medicineId,
    'medicineName': medicineName,
    'doseDescription': doseDescription,
    'scheduledTime': scheduledTime.toIso8601String(),
    if (recurrence != const DoseRecurrence.daily())
      'recurrence': recurrence.toJson(),
    'isTaken': isTaken,
    'takenAt': takenAt?.toIso8601String(),
    'assignedMemberName': assignedMemberName,
    'assignedMemberId': assignedMemberId,
    'takenByName': takenByName,
  };

  factory ScheduledDose.fromJson(Map<String, dynamic> j) => ScheduledDose(
    id: j['id'] as String,
    medicineId: j['medicineId'] as String,
    medicineName: j['medicineName'] as String,
    doseDescription: j['doseDescription'] as String,
    scheduledTime: parseDate(j['scheduledTime'])!,
    recurrence: DoseRecurrence.fromJson(j['recurrence']),
    isTaken: j['isTaken'] as bool,
    takenAt: parseDate(j['takenAt']),
    assignedMemberName: j['assignedMemberName'] as String,
    assignedMemberId: j['assignedMemberId'] as String?,
    takenByName: j['takenByName'] as String?,
  );
}
