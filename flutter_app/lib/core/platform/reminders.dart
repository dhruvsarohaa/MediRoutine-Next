import 'dart:async';
import 'dart:convert';

import '../../models/dose_recurrence.dart';
import '../util/dates.dart';

/// A repeating reminder at the dose's local hour and minute.
class ReminderRequest {
  const ReminderRequest({
    required this.id,
    required this.doseId,
    required this.medicineId,
    required this.medicineName,
    required this.title,
    required this.body,
    required this.hour,
    required this.minute,
    this.takenLabel = 'Taken',
    this.skipLabel = 'Skip',
    this.recurrence = const DoseRecurrence.daily(),
    this.suppressedDate,
  });

  /// Stable notification id derived from the dose id ([reminderIdFor]).
  final int id;
  final String doseId;
  final String medicineId;
  final String medicineName;
  final String title;
  final String body;
  final String takenLabel;
  final String skipLabel;
  final int hour;
  final int minute;

  final DoseRecurrence recurrence;

  /// The calendar date already marked as taken.
  final DateTime? suppressedDate;

  bool isDueOn(DateTime date) =>
      recurrence.includes(date) &&
      (suppressedDate == null ||
          calendarDaysBetween(suppressedDate!, date) != 0);

  String get payload =>
      jsonEncode({'doseId': doseId, 'medicineName': medicineName});

  @override
  bool operator ==(Object other) =>
      other is ReminderRequest &&
      other.id == id &&
      other.doseId == doseId &&
      other.medicineId == medicineId &&
      other.medicineName == medicineName &&
      other.title == title &&
      other.body == body &&
      other.takenLabel == takenLabel &&
      other.skipLabel == skipLabel &&
      other.hour == hour &&
      other.minute == minute &&
      other.recurrence == recurrence &&
      other.suppressedDate == suppressedDate;

  @override
  int get hashCode => Object.hash(
    id,
    doseId,
    medicineId,
    medicineName,
    title,
    body,
    takenLabel,
    skipLabel,
    hour,
    minute,
    recurrence,
    suppressedDate,
  );
}

/// What the user did with a reminder (`UNNotificationAction`s, NotificationManager.swift:24-37).
enum ReminderAction { taken, skipped, open }

class ReminderResponse {
  const ReminderResponse({
    required this.doseId,
    required this.medicineName,
    required this.action,
    this.date,
  });

  final String doseId;
  final String medicineName;
  final ReminderAction action;
  final DateTime? date;

  static const takenActionId = 'TAKEN_ACTION';
  static const skipActionId = 'SKIP_ACTION';

  /// Reads the JSON payload written by [ReminderRequest.payload]; null when it is not ours.
  static ReminderResponse? parse(String? payload, String? actionId) {
    if (payload == null) return null;
    try {
      final j = jsonDecode(payload) as Map<String, dynamic>;
      return ReminderResponse(
        doseId: (j['doseId'] as String?) ?? '',
        medicineName: (j['medicineName'] as String?) ?? 'Medicine',
        date: parseDate(j['date']),
        action: switch (actionId) {
          takenActionId => ReminderAction.taken,
          skipActionId => ReminderAction.skipped,
          _ => ReminderAction.open,
        },
      );
    } on Object {
      return null;
    }
  }
}

enum ReminderPermission { granted, denied, unsupported }

class ReminderStatus {
  const ReminderStatus({
    required this.permission,
    this.exactAllowed = true,
    this.inTabOnly = false,
    this.timeZoneReady = true,
  });

  /// Notifications are shown / reminders can fire.
  final ReminderPermission permission;

  /// Android 12+: exact alarms allowed. Without it reminders can arrive minutes late.
  final bool exactAllowed;

  /// Web: reminders only fire while this browser tab is open.
  final bool inTabOnly;

  /// Android: false means the device zone could not be read, so wall-clock reminders are paused.
  final bool timeZoneReady;

  static const unsupported = ReminderStatus(
    permission: ReminderPermission.unsupported,
  );
}

/// Returns at most one reminder due in the current local minute and tracks each reminder by its
/// local date/minute. Shared by web's in-tab delivery and Android's foreground alert callback.
class ReminderDueQueue {
  List<ReminderRequest> _reminders = const [];
  final _firedMinute = <int, String>{};

  void replace(List<ReminderRequest> reminders) {
    _reminders = List.of(reminders);
  }

  ReminderRequest? takeDue(DateTime now) {
    final stamp =
        '${now.year}-${now.month}-${now.day} ${now.hour}:${now.minute}';
    for (final reminder in _reminders) {
      if (reminder.hour != now.hour || reminder.minute != now.minute) continue;
      if (!reminder.isDueOn(now)) continue;
      if (_firedMinute[reminder.id] == stamp) continue;
      _firedMinute[reminder.id] = stamp;
      return reminder;
    }
    return null;
  }
}

/// Platform side of reminders, behind an interface so the store can be tested without a device.
abstract class ReminderService {
  /// Prepares the platform. [onResponse] receives taps and Taken / Skip actions (also the one that
  /// started the app). [onDue] is called when a reminder fires while the app can show it itself
  /// (web tab, or a test reminder).
  Future<void> init({
    required void Function(ReminderResponse response) onResponse,
    void Function(ReminderRequest due)? onDue,
  });

  Future<ReminderStatus> status();

  /// Asks for notification (and exact alarm) permission. Returns the new status.
  Future<ReminderStatus> requestPermission();

  /// Replaces every scheduled reminder with [reminders].
  Future<void> scheduleAll(List<ReminderRequest> reminders);

  /// Shows [reminder] after [delay] (the "Fire Real Notification" / "Test Push" buttons).
  Future<void> fireTest(ReminderRequest reminder, Duration delay);

  /// Shows a plain notification right now (family sync: "Ayush took Paracetamol"). Does nothing where
  /// the platform cannot show one.
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  });

  Future<void> dispose();
}

/// Does nothing (tests, platforms without reminders).
class NoopReminderService implements ReminderService {
  final scheduled = <List<ReminderRequest>>[];
  final tests = <ReminderRequest>[];
  final shown = <({String title, String body})>[];

  @override
  Future<void> init({
    required void Function(ReminderResponse response) onResponse,
    void Function(ReminderRequest due)? onDue,
  }) async {}

  @override
  Future<ReminderStatus> status() async => ReminderStatus.unsupported;

  @override
  Future<ReminderStatus> requestPermission() async =>
      ReminderStatus.unsupported;

  @override
  Future<void> scheduleAll(List<ReminderRequest> reminders) async =>
      scheduled.add(List.of(reminders));

  @override
  Future<void> fireTest(ReminderRequest reminder, Duration delay) async =>
      tests.add(reminder);

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async => shown.add((title: title, body: body));

  @override
  Future<void> dispose() async {}
}

/// Non-negative 31-bit notification id for a dose id (FNV-1a), so a dose keeps its id between runs.
int reminderIdFor(String doseId) {
  var h = 0x811c9dc5;
  for (final c in doseId.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h & 0x7FFFFFFF;
}
