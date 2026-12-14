import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'reminders.dart';

/// Scheduled doses use Android's boot-restored calendar alarm receiver. The notification plugin
/// still handles permissions, test notifications and immediate family updates.
class AndroidReminderService implements ReminderService {
  AndroidReminderService([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  void Function(ReminderRequest due)? _onDue;
  final _timers = <Timer>[];
  final ReminderDueQueue _dueQueue = ReminderDueQueue();
  Timer? _foregroundTicker;
  Future<void> _alarmUpdate = Future<void>.value();
  static const _calendarAlarms = MethodChannel('mediroutine/dose_alarms');

  // A new channel is needed because Android keeps the sound/importance settings of an
  // existing channel even when the app changes its configuration.
  static const _channelId = 'medicine_reminders_v2';

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> init({
    required void Function(ReminderResponse response) onResponse,
    void Function(ReminderRequest due)? onDue,
  }) async {
    _onDue = onDue;
    void receiveNativeResponse(Object? value) {
      if (value is! Map) return;
      final response = ReminderResponse.parse(
        value['payload'] as String?,
        value['action'] as String?,
      );
      if (response != null) onResponse(response);
    }

    _calendarAlarms.setMethodCallHandler((call) async {
      if (call.method == 'response') receiveNativeResponse(call.arguments);
    });
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) {
        final parsed = ReminderResponse.parse(r.payload, r.actionId);
        if (parsed != null) onResponse(parsed);
      },
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        'Medicine reminders',
        description: 'Reminders for your scheduled doses',
        importance: Importance.max,
        playSound: true,
      ),
    );
    // The app may have been started by tapping a reminder or one of its buttons.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final r = launch?.notificationResponse;
    if (launch?.didNotificationLaunchApp == true && r != null) {
      final parsed = ReminderResponse.parse(r.payload, r.actionId);
      if (parsed != null) onResponse(parsed);
    }
    receiveNativeResponse(
      await _calendarAlarms.invokeMethod<Object>('getResponse'),
    );
    // UNUserNotificationCenter calls the app delegate when a reminder is delivered in the
    // foreground, where Swift plays its chime and spoken reminder. Android's local-notification
    // plugin has no delivery callback, so poll the same wall-clock minute while the process runs.
    // The OS scheduled notification remains responsible for delivery if the process is stopped.
    _foregroundTicker = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(_checkForegroundDue()),
    );
  }

  @override
  Future<ReminderStatus> status() async {
    final enabled = await _android?.areNotificationsEnabled() ?? false;
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    return ReminderStatus(
      permission: enabled
          ? ReminderPermission.granted
          : ReminderPermission.denied,
      exactAllowed: exact,
    );
  }

  @override
  Future<ReminderStatus> requestPermission() async {
    await _android?.requestNotificationsPermission();
    await _android?.requestExactAlarmsPermission();
    return status();
  }

  NotificationDetails _details(ReminderRequest request) => NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      'Medicine reminders',
      channelDescription: 'Reminders for your scheduled doses',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      category: AndroidNotificationCategory.reminder,
      actions: [
        AndroidNotificationAction(
          ReminderResponse.takenActionId,
          '✓ ${request.takenLabel}',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          ReminderResponse.skipActionId,
          '✕ ${request.skipLabel}',
          showsUserInterface: true,
        ),
      ],
    ),
  );

  @override
  Future<void> scheduleAll(List<ReminderRequest> reminders) {
    _dueQueue.replace(reminders);
    _alarmUpdate = _alarmUpdate.then(
      (_) => _replaceAlarms(reminders),
      onError: (Object _, StackTrace _) => _replaceAlarms(reminders),
    );
    return _alarmUpdate;
  }

  Future<void> _replaceAlarms(List<ReminderRequest> reminders) async {
    // Cancel pending alarms from releases that used the plugin's daily scheduler.
    await _plugin.cancelAllPendingNotifications();
    await _calendarAlarms.invokeMethod<void>(
      'replace',
      jsonEncode([
        for (final r in reminders)
          {
            ...r.recurrence.toJson(),
            'id': r.id,
            'doseId': r.doseId,
            'medicineName': r.medicineName,
            'title': r.title,
            'body': r.body,
            'hour': r.hour,
            'minute': r.minute,
            'takenLabel': r.takenLabel,
            'skipLabel': r.skipLabel,
            if (r.suppressedDate case final date?)
              'suppressedDate': date.toIso8601String(),
          },
      ]),
    );
  }

  Future<void> _checkForegroundDue() async {
    final current = await status();
    if (current.permission != ReminderPermission.granted) return;
    final due = _dueQueue.takeDue(DateTime.now());
    if (due != null) _onDue?.call(due);
  }

  @override
  Future<void> fireTest(ReminderRequest reminder, Duration delay) async {
    var status = await this.status();
    if (status.permission != ReminderPermission.granted) {
      status = await requestPermission();
      if (status.permission != ReminderPermission.granted) return;
    }
    _timers.add(
      Timer(delay, () async {
        await _plugin.show(
          id: reminder.id,
          title: reminder.title,
          body: reminder.body,
          notificationDetails: _details(reminder),
          payload: reminder.payload,
        );
        _onDue?.call(reminder);
      }),
    );
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    final status = await this.status();
    if (status.permission != ReminderPermission.granted) return;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Medicine reminders',
          channelDescription: 'Reminders for your scheduled doses',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
        ),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _calendarAlarms.setMethodCallHandler(null);
    _foregroundTicker?.cancel();
    for (final t in _timers) {
      t.cancel();
    }
  }
}
