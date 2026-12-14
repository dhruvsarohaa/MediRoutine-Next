import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/platform/reminders.dart';
import 'package:mediroutine/models/dose_recurrence.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;

  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore(await SharedPreferences.getInstance(), clock: () => now)
      ..load();
  }

  void add(AppStore store, DoseRepeat repeat, {List<int> weekdays = const []}) {
    store.addMedicine(
      name: 'QA ${repeat.name}',
      dosage: '1 mg',
      form: MedicineForm.tablet,
      quantity: 2,
      timing: MealTiming.afterFood,
      time: store.now,
      memberName: store.userName,
      memberId: store.thisPhoneProfile?.id,
      repeat: repeat,
      weekdays: weekdays,
    );
  }

  setUp(() => now = DateTime(2026, 12, 7, 8));

  test(
    'family receives off-day slots and keeps recurrence after date rollover',
    () async {
      final first = await freshStore();
      final second = await freshStore();
      final cloud = FakeCloud();
      final uploader = FakeSyncService(cloud);
      await first.attachSync(uploader);
      await second.attachSync(FakeSyncService(cloud));
      final invite = await first.createFamily();
      await second.joinFamily(invite);
      add(first, DoseRepeat.weekly, weekdays: [DateTime.tuesday]);
      add(
        first,
        DoseRepeat.specificDays,
        weekdays: [DateTime.wednesday, DateTime.friday],
      );

      expect(second.todaySchedule, isEmpty);
      expect(second.scheduledDoseSlots, hasLength(2));
      expect(
        second.buildReminders().map((r) => r.recurrence.repeat),
        unorderedEquals([DoseRepeat.weekly, DoseRepeat.specificDays]),
      );
      now = DateTime(2026, 12, 8, 8);
      final pushes = uploader.pushed;
      first.checkDayRollover();
      expect(uploader.pushed, pushes);
      expect(second.todaySchedule.single.recurrence.repeat, DoseRepeat.weekly);
      second.toggleDoseTaken(second.todaySchedule.single.id);
      expect(first.todaySchedule.single.isTaken, isTrue);
      expect(
        first
            .buildReminders()
            .firstWhere((r) => r.recurrence.repeat == DoseRepeat.weekly)
            .suppressedDate,
        DateTime(2026, 12, 8),
      );
      now = DateTime(2026, 12, 9, 8);
      expect(
        second.todaySchedule.single.recurrence.repeat,
        DoseRepeat.specificDays,
      );
      expect(second.todaySchedule.single.isTaken, isFalse);
      now = DateTime(2026, 12, 15, 8);
      expect(second.todaySchedule.single.recurrence.repeat, DoseRepeat.weekly);
      expect(second.todaySchedule.single.isTaken, isFalse);
    },
  );

  test('off-day actions and stale reminder dates never deduct stock', () async {
    final store = await freshStore();
    add(store, DoseRepeat.alternateDays);
    final slot = store.scheduledDoseSlots.single;
    final medicine = store.medicines.single;
    final oldDate = now;
    now = DateTime(2026, 12, 8, 8);
    store.toggleDoseTaken(slot.id);
    store.markAllDosesTaken();
    expect(medicine.stockCount, 30);
    now = DateTime(2026, 12, 9, 8);
    store.handleReminderResponse(
      ReminderResponse(
        doseId: slot.id,
        medicineName: slot.medicineName,
        action: ReminderAction.taken,
        date: oldDate,
      ),
    );
    expect(medicine.stockCount, 30);
    store.toggleDoseTaken(slot.id);
    expect(medicine.stockCount, 28);
    expect(store.todaySchedule.single.isTaken, isTrue);
  });
}
