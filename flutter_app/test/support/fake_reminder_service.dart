import 'package:mediroutine/core/platform/reminders.dart';

class FakeReminderService extends NoopReminderService {
  FakeReminderService({
    this.currentStatus = const ReminderStatus(
      permission: ReminderPermission.granted,
    ),
    this.permissionResult,
  });

  ReminderStatus currentStatus;
  ReminderStatus? permissionResult;
  int permissionRequests = 0;
  void Function(ReminderResponse response)? onResponse;
  void Function(ReminderRequest due)? onDue;

  @override
  Future<void> init({
    required void Function(ReminderResponse response) onResponse,
    void Function(ReminderRequest due)? onDue,
  }) async {
    this.onResponse = onResponse;
    this.onDue = onDue;
  }

  @override
  Future<ReminderStatus> status() async => currentStatus;

  @override
  Future<ReminderStatus> requestPermission() async {
    permissionRequests++;
    currentStatus = permissionResult ?? currentStatus;
    return currentStatus;
  }
}
