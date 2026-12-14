import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/platform/reminders.dart';
import 'package:mediroutine/core/platform/reminders_web.dart';
import 'package:mediroutine/models/dose_recurrence.dart';

void main() {
  test('reminder ids are stable, non-negative 31-bit values', () {
    final id = reminderIdFor('dose-abc');
    expect(reminderIdFor('dose-abc'), id);
    expect(reminderIdFor('dose-def'), isNot(id));
    expect(id, inInclusiveRange(0, 0x7fffffff));
  });

  test(
    'calendar rules preserve alternate days over month and year boundaries',
    () {
      final repeat = DoseRecurrence(
        repeat: DoseRepeat.alternateDays,
        startDate: DateTime(2026, 12, 31),
      );
      expect(DoseRecurrence.fromJson(repeat.toJson()), repeat);
      expect(repeat.includes(DateTime(2026, 12, 29)), isFalse);
      expect(repeat.includes(DateTime(2026, 12, 31)), isTrue);
      expect(repeat.includes(DateTime(2027, 1, 1)), isFalse);
      expect(repeat.includes(DateTime(2027, 1, 2)), isTrue);
    },
  );

  test(
    'response parser accepts actions and safely rejects foreign payloads',
    () {
      const payload =
          '{"doseId":"dose-1","medicineName":"Vitamin D","date":"2026-03-08"}';
      expect(
        ReminderResponse.parse(payload, ReminderResponse.takenActionId)?.action,
        ReminderAction.taken,
      );
      expect(
        ReminderResponse.parse(payload, ReminderResponse.skipActionId)?.action,
        ReminderAction.skipped,
      );
      expect(
        ReminderResponse.parse(payload, null)?.action,
        ReminderAction.open,
      );
      expect(ReminderResponse.parse('{bad json', null), isNull);
      expect(ReminderResponse.parse(null, null), isNull);
      expect(ReminderResponse.parse('[]', null), isNull);
      expect(ReminderResponse.parse(payload, null)?.date, DateTime(2026, 3, 8));
    },
  );

  test('web reminders fire once per minute, queue simultaneous doses, and skip taken', () async {
    var now = DateTime(2026, 3, 8, 8, 0);
    final due = <String>[];
    final service = InTabReminderService(clock: () => now);
    addTearDown(service.dispose);
    await service.init(
      onResponse: (_) {},
      onDue: (reminder) => due.add(reminder.doseId),
    );
    await service.scheduleAll([
      _request('a', 8),
      _request(
        'b',
        8,
        recurrence: DoseRecurrence(
          repeat: DoseRepeat.specificDays,
          startDate: now,
          weekdays: [DateTime.sunday, DateTime.wednesday],
        ),
      ),
      _request('c', 8, suppressedDate: DateTime(2026, 3, 8)),
      _request(
        'd',
        8,
        recurrence: DoseRecurrence(
          repeat: DoseRepeat.weekly,
          startDate: now,
          weekdays: [DateTime.monday],
        ),
      ),
    ]);

    service.check();
    service.check();
    service.check();
    expect(due, ['a', 'b']);

    now = now.add(const Duration(days: 1));
    service.check();
    service.check();
    service.check();
    expect(due, ['a', 'b', 'a', 'c', 'd']);
    expect((await service.status()).inTabOnly, isTrue);
  });

  test('web test reminder uses the injected due callback', () async {
    final due = <String>[];
    final service = InTabReminderService();
    addTearDown(service.dispose);
    await service.init(
      onResponse: (_) {},
      onDue: (reminder) => due.add(reminder.doseId),
    );
    await service.fireTest(_request('test-dose', 8), Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(due, ['test-dose']);
  });
}

ReminderRequest _request(
  String doseId,
  int hour, {
  DateTime? suppressedDate,
  DoseRecurrence recurrence = const DoseRecurrence.daily(),
}) => ReminderRequest(
  id: reminderIdFor(doseId),
  doseId: doseId,
  medicineId: 'med-$doseId',
  medicineName: 'Medicine $doseId',
  title: 'Time for Medicine $doseId',
  body: 'Test reminder.',
  hour: hour,
  minute: 0,
  suppressedDate: suppressedDate,
  recurrence: recurrence,
);
