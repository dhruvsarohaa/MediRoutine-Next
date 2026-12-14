import '../core/util/dates.dart';
import 'medicine.dart';

/// `enum NotificationType` (Models.swift:166-192). Icons/colours are added with the
/// Notification Center slice (S5).
enum NotificationType {
  lowStock('Low Stock Alert'),
  expiryAlert('Medicine Expiry'),
  doseReminder('Dose Reminder'),
  doctorAppointment('Doctor Appointment'),
  healthAlert('Clinical Insight');

  const NotificationType(this.value);

  final String value;

  static NotificationType fromValue(Object? v) =>
      NotificationType.values.firstWhere(
        (e) => e.value == v,
        orElse: () => NotificationType.healthAlert,
      );
}

/// `struct AppNotification` (Models.swift:194-212).
class AppNotification {
  AppNotification({
    String? id,
    required this.title,
    required this.message,
    required this.type,
    DateTime? timestamp,
    this.isRead = false,
    this.relatedMedicineId,
    this.relatedDoctorId,
    this.actionTitle,
  }) : id = id ?? newId(),
       timestamp = timestamp ?? DateTime.now();

  final String id;
  String title;
  String message;
  NotificationType type;
  DateTime timestamp;
  bool isRead;
  String? relatedMedicineId;
  String? relatedDoctorId;
  String? actionTitle;

  String timeAgoString([DateTime? now]) {
    final diff = (now ?? DateTime.now()).difference(timestamp).inSeconds;
    if (diff < 60) return 'Just now';
    if (diff < 3600) return '${diff ~/ 60}m ago';
    if (diff < 86400) return '${diff ~/ 3600}h ago';
    return '${diff ~/ 86400}d ago';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'message': message,
    'type': type.value,
    'timestamp': timestamp.toIso8601String(),
    'isRead': isRead,
    'relatedMedicineId': relatedMedicineId,
    'relatedDoctorId': relatedDoctorId,
    'actionTitle': actionTitle,
  };

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    title: j['title'] as String,
    message: j['message'] as String,
    type: NotificationType.fromValue(j['type']),
    timestamp: parseDate(j['timestamp']),
    isRead: j['isRead'] as bool,
    relatedMedicineId: j['relatedMedicineId'] as String?,
    relatedDoctorId: j['relatedDoctorId'] as String?,
    actionTitle: j['actionTitle'] as String?,
  );
}
