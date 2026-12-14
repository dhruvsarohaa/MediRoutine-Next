import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/platform/reminders.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_reminder_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    return store;
  }

  test(
    'seeds one reminder per scheduled dose and defers taken dose to tomorrow',
    () async {
      final store = await freshStore();
      final reminders = store.buildReminders();
      expect(reminders, hasLength(store.todaySchedule.length));
      expect(reminders.map((r) => r.id).toSet(), hasLength(reminders.length));
      final takenDose = store.todaySchedule.singleWhere((dose) => dose.isTaken);
      expect(
        reminders.singleWhere((r) => r.doseId == takenDose.id).suppressedDate,
        DateTime(2026, 10, 27),
      );
      expect(
        reminders.where((r) => r.suppressedDate == null).length,
        store.todaySchedule.length - 1,
      );
      expect(
        reminders.every((r) => r.body.contains('Tap Taken or Skip.')),
        isTrue,
      );
    },
  );

  test(
    'attaches service, syncs only changed reminder lists, and refreshes status',
    () async {
      final store = await freshStore();
      final service = FakeReminderService(
        currentStatus: const ReminderStatus(
          permission: ReminderPermission.denied,
        ),
        permissionResult: const ReminderStatus(
          permission: ReminderPermission.granted,
          exactAllowed: false,
        ),
      );
      await store.attachReminders(service);
      expect(store.reminderStatus.permission, ReminderPermission.denied);
      expect(service.scheduled, hasLength(1));
      expect(service.scheduled.single, store.buildReminders());

      store.notifyListeners();
      expect(service.scheduled, hasLength(1));
      store.toggleDoseTaken(
        store.todaySchedule.firstWhere((d) => !d.isTaken).id,
      );
      expect(service.scheduled, hasLength(2));
      expect(service.scheduled.last, store.buildReminders());

      await store.requestReminderPermission();
      expect(service.permissionRequests, 1);
      expect(store.reminderStatus.permission, ReminderPermission.granted);
      expect(store.reminderStatus.exactAllowed, isFalse);
    },
  );

  test(
    'first scheduled medicine requests notification permission once',
    () async {
      final store = await freshStore();
      final service = FakeReminderService(
        currentStatus: const ReminderStatus(
          permission: ReminderPermission.denied,
        ),
        permissionResult: const ReminderStatus(
          permission: ReminderPermission.granted,
          exactAllowed: true,
        ),
      );
      await store.attachReminders(service);

      store.addScheduledMedicine(
        name: 'SOS stock only',
        dosage: '1 tablet',
        form: MedicineForm.tablet,
        quantity: 1,
        timing: MealTiming.anytime,
        times: const [],
        memberName: 'Ayush',
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(service.permissionRequests, 0);

      store.addScheduledMedicine(
        name: 'New scheduled medicine',
        dosage: '10 mg',
        form: MedicineForm.tablet,
        quantity: 1,
        timing: MealTiming.afterFood,
        times: [DateTime(2026, 10, 27, 15)],
        memberName: 'Ayush',
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(service.permissionRequests, 1);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          AppStore.kReminderPermissionAsked,
        ),
        isTrue,
      );

      store.addMedicine(
        name: 'Another medicine',
        dosage: '10 mg',
        form: MedicineForm.tablet,
        quantity: 1,
        timing: MealTiming.afterFood,
        time: DateTime(2026, 10, 27, 16),
        memberName: 'Ayush',
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(service.permissionRequests, 1);
    },
  );

  test(
    'skips schedule entries without a medicine and stock-only entries',
    () async {
      final store = await freshStore();
      final initialCount = store.buildReminders().length;
      store.medicines.add(
        Medicine(
          id: 'stock-only-sos-medicine',
          name: 'SOS kit medicine',
          dosage: '1 tablet',
        ),
      );
      expect(store.buildReminders(), hasLength(initialCount));
      expect(
        store.buildReminders().any(
          (r) => r.medicineId == 'stock-only-sos-medicine',
        ),
        isFalse,
      );

      final missingMedicineDose = store.todaySchedule.first;
      missingMedicineDose.medicineId = 'medicine-no-longer-in-inventory';
      expect(store.buildReminders(), hasLength(initialCount - 1));
      expect(
        store.buildReminders().any((r) => r.doseId == missingMedicineDose.id),
        isFalse,
      );
    },
  );

  test(
    'Taken records dose and stock; Skip never untakes an already taken dose',
    () async {
      final store = await freshStore();
      final pending = store.todaySchedule.firstWhere((d) => !d.isTaken);
      final medicine = store.medicineById(pending.medicineId)!;
      final before = medicine.stockCount;
      store.handleReminderResponse(
        ReminderResponse(
          doseId: pending.id,
          medicineName: pending.medicineName,
          action: ReminderAction.taken,
        ),
      );
      expect(pending.isTaken, isTrue);
      expect(
        medicine.stockCount,
        before - pending.quantityPerDose(fallback: 1),
      );
      expect(
        store.notifications.first.title,
        'Dose Taken: ${pending.medicineName}',
      );
      final reopened = AppStore(
        await SharedPreferences.getInstance(),
        clock: () => DateTime(2026, 10, 27, 14, 7),
      )..load();
      expect(
        reopened.todaySchedule.singleWhere((d) => d.id == pending.id).isTaken,
        isTrue,
      );
      expect(
        reopened.notifications.any(
          (n) => n.title == 'Dose Taken: ${pending.medicineName}',
        ),
        isTrue,
      );

      final afterTakenStock = medicine.stockCount;
      store.handleReminderResponse(
        ReminderResponse(
          doseId: pending.id,
          medicineName: pending.medicineName,
          action: ReminderAction.skipped,
        ),
      );
      expect(pending.isTaken, isTrue);
      expect(medicine.stockCount, afterTakenStock);
      expect(
        store.notifications.first.title,
        'Dose Skipped: ${pending.medicineName}',
      );
      expect(
        store.notifications.first.message,
        'Marked as skipped from the reminder.',
      );
    },
  );

  test('unknown reminder is ignored and Open selects Schedule', () async {
    final store = await freshStore();
    final initialNotifications = store.notifications.length;
    final initialStock = store.medicines.map((m) => m.stockCount).toList();
    store.handleReminderResponse(
      const ReminderResponse(
        doseId: 'unknown-dose',
        medicineName: 'Unknown',
        action: ReminderAction.taken,
      ),
    );
    expect(store.notifications, hasLength(initialNotifications));
    expect(store.medicines.map((m) => m.stockCount), initialStock);

    store.selectedTab = 0;
    store.handleReminderResponse(
      const ReminderResponse(
        doseId: 'dose-1',
        medicineName: 'Medicine',
        action: ReminderAction.open,
      ),
    );
    expect(store.selectedTab, 1);
  });

  test(
    'test reminder text is clear and does not make a health guarantee',
    () async {
      final store = await freshStore();
      final service = FakeReminderService();
      await store.attachReminders(service);
      await store.fireTestReminder();
      expect(service.tests, hasLength(1));
      expect(service.tests.single.title, contains('Medicine Due Now'));
      expect(service.tests.single.body, contains('This is a test reminder.'));
      expect(service.tests.single.body, contains('Choose Taken or Skip.'));
      expect(
        service.tests.single.body,
        isNot(contains('protects your vital health')),
      );
      expect(
        service.tests.single.body,
        isNot(contains('therapeutic blood levels')),
      );

      for (final id in store.medicines.map((m) => m.id).toList()) {
        store.deleteMedicine(id);
      }
      await store.fireTestReminder();
      expect(service.tests.last.title, 'Test Push');
      expect(service.tests.last.medicineName, 'Test Push');
      expect(
        service.tests.last.body,
        'This is a test reminder. Choose Taken or Skip.',
      );
    },
  );
}
