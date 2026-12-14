import 'package:material_ui/material_ui.dart';

import '../../models/app_notification.dart';

/// `NotificationType.iconName` / `iconColorHex` (Models.swift:173-191). Material icons stand in
/// for the SF Symbols (no exact parity).
extension NotificationTypeStyle on NotificationType {
  IconData get icon => switch (this) {
    NotificationType.lowStock =>
      Icons.warning_rounded, // exclamationmark.triangle.fill
    NotificationType.expiryAlert =>
      Icons.hourglass_bottom, // hourglass.bottomhalf.filled
    NotificationType.doseReminder =>
      Icons.notifications_active, // bell.badge.fill
    NotificationType.doctorAppointment =>
      Icons.medical_services_outlined, // stethoscope
    NotificationType.healthAlert => Icons.monitor_heart, // waveform.path.ecg
  };

  Color get color => switch (this) {
    NotificationType.lowStock => const Color(0xFFF59E0B),
    NotificationType.expiryAlert => const Color(0xFFEF4444),
    NotificationType.doseReminder => const Color(0xFF3B82F6),
    NotificationType.doctorAppointment => const Color(0xFF10B981),
    NotificationType.healthAlert => const Color(0xFF8B5CF6),
  };
}
