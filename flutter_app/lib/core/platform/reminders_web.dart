import 'dart:async';

import 'reminders.dart';

/// Web reminders: **no parity with Android.** A browser tab cannot be woken when it is closed, so
/// reminders fire only while the MediRoutine tab is open (checked every 20 seconds); the app then
/// shows its own reminder card with Taken / Skip. The UI says this plainly.
class InTabReminderService implements ReminderService {
  InTabReminderService({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final ReminderDueQueue _dueQueue = ReminderDueQueue();
  Timer? _ticker;
  void Function(ReminderRequest due)? _onDue;
  final _timers = <Timer>[];

  @override
  Future<void> init({
    required void Function(ReminderResponse response) onResponse,
    void Function(ReminderRequest due)? onDue,
  }) async {
    _onDue = onDue;
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) => check());
  }

  /// Fires reminders whose hour and minute is the current minute (once per day and minute).
  void check() {
    final due = _dueQueue.takeDue(_clock());
    if (due != null) _onDue?.call(due);
  }

  @override
  Future<ReminderStatus> status() async => const ReminderStatus(
    permission: ReminderPermission.granted,
    inTabOnly: true,
  );

  @override
  Future<ReminderStatus> requestPermission() => status();

  @override
  Future<void> scheduleAll(List<ReminderRequest> reminders) async =>
      _dueQueue.replace(reminders);

  @override
  Future<void> fireTest(ReminderRequest reminder, Duration delay) async {
    _timers.add(Timer(delay, () => _onDue?.call(reminder)));
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    for (final t in _timers) {
      t.cancel();
    }
  }
}
