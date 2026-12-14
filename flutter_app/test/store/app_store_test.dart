import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/models/app_notification.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Tuesday 27 Oct 2026, 14:07 (the date in your iOS screenshot).
  var clock = DateTime(2026, 10, 27, 14, 7);

  Future<AppStore> freshStore([Map<String, Object> initial = const {}]) async {
    SharedPreferences.setMockInitialValues(initial);
    final prefs = await SharedPreferences.getInstance();
    return AppStore(prefs, clock: () => clock)..load(includeDemoData: true);
  }

  Future<AppStore> reopen() async =>
      AppStore(await SharedPreferences.getInstance(), clock: () => clock)
        ..load();

  setUp(() => clock = DateTime(2026, 10, 27, 14, 7));

  test(
    'fresh install starts empty and creates only the onboarding profile',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var store = AppStore(prefs, clock: () => clock)..load();
      expect(store.userName, isEmpty);
      expect(store.connectedWristband.isConnected, isFalse);
      for (final collection in [
        store.medicines,
        store.todaySchedule,
        store.familyMembers,
        store.emergencyContacts,
        store.vitals,
        store.medicalDocuments,
        store.appointments,
        store.doctors,
        store.notifications,
        store.adherenceStats,
        store.voiceInteractions,
      ]) {
        expect(collection, isEmpty);
      }
      expect(store.unreadNotificationsCount, 0);

      store.completeOnboarding(name: 'New Tester', age: 42);
      store = AppStore(prefs, clock: () => clock)..load();
      expect(store.thisPhoneProfile?.name, 'New Tester');
      expect(store.familyMembers, hasLength(1));
      expect(store.medicines, isEmpty);
      expect(store.todaySchedule, isEmpty);
      expect(store.emergencyContacts, isEmpty);
    },
  );

  test('explicit demo mode loads the iOS fixtures', () async {
    final store = await freshStore();
    expect(store.medicines.map((m) => m.name), [
      'Paracetamol',
      'Vitamin D3',
      'Atorvastatin',
      'Metformin',
    ]);
    expect(store.todaySchedule.map((d) => d.timeString), [
      '08:00 AM',
      '12:30 PM',
      '06:00 PM',
      '09:30 PM',
    ]);
    expect(store.todaySchedule.where((d) => d.isTaken).length, 1);
    expect(store.familyMembers.map((m) => m.name), [
      'Rohan',
      'Sunita',
      'Ayush',
      'Aarav',
    ]);
    expect(store.unreadNotificationsCount, 3);
  });

  test('toggle taken consumes quantityPerDose; untoggle restores it', () async {
    final store = await freshStore();
    final dose = store.todaySchedule[1]; // Vitamin D3, stock 15
    final med = store.medicineById(dose.medicineId)!;

    store.toggleDoseTaken(dose.id);
    expect(dose.isTaken, isTrue);
    expect(dose.takenAt, clock);
    expect(med.stockCount, 14);

    store.toggleDoseTaken(dose.id);
    expect(dose.isTaken, isFalse);
    expect(dose.takenAt, isNull);
    expect(med.stockCount, 15);
  });

  test('taking a low-stock medicine adds one low-stock notification, not duplicates', () async {
    final store = await freshStore();
    final atorva = store.todaySchedule[2];
    final med = store.medicineById(atorva.medicineId)!..stockCount = 6;
    store.notifications.clear();

    store.toggleDoseTaken(atorva.id); // 6 -> 5 = threshold -> low
    expect(med.stockCount, 5);
    expect(
      store.notifications.where((n) => n.type == NotificationType.lowStock),
      hasLength(1),
    );
    expect(store.notifications.first.message, '5 pills left');

    store.toggleDoseTaken(atorva.id);
    store.toggleDoseTaken(atorva.id);
    expect(
      store.notifications.where((n) => n.type == NotificationType.lowStock),
      hasLength(1),
    );
  });

  test(
    'fix Q5(a): Take All subtracts each dose quantity and raises low stock',
    () async {
      final store = await freshStore();
      final vitD = store.todaySchedule[1];
      vitD.doseDescription = '2 capsule • After food';
      final vitDMed = store.medicineById(vitD.medicineId)!; // 15
      final metformin = store.medicineById(
        store.todaySchedule[3].medicineId,
      )!; // 4, already low
      store.notifications.clear();

      store.markAllDosesTaken();

      expect(store.todaySchedule.every((d) => d.isTaken), isTrue);
      expect(
        vitDMed.stockCount,
        13,
        reason: 'Swift subtracted 1 regardless of quantity',
      );
      expect(metformin.stockCount, 3);
      expect(
        store.notifications.where(
          (n) =>
              n.relatedMedicineId == metformin.id &&
              n.type == NotificationType.lowStock,
        ),
        hasLength(1),
      );
      expect(
        store.medicineById(store.todaySchedule[0].medicineId)!.stockCount,
        24,
        reason: 'already-taken Paracetamol is untouched',
      );
    },
  );

  test('refill adds stock, renews an expiring batch and clears its low-stock alert', () async {
    final store = await freshStore();
    final paracetamol = store.medicines[0]; // expires in 7 days
    final metformin = store.medicines[3];

    store.refillMedicine(paracetamol.id);
    expect(paracetamol.stockCount, 54);
    expect(paracetamol.expiryDate, DateTime(2027, 4, 27, 14, 7));

    store.refillMedicine(metformin.id);
    expect(metformin.stockCount, 34);
    expect(
      store.notifications.any(
        (n) =>
            n.relatedMedicineId == metformin.id &&
            n.type == NotificationType.lowStock,
      ),
      isFalse,
    );
    expect(
      store.unreadNotificationsCount,
      store.notifications.where((n) => !n.isRead).length,
    );
  });

  test(
    'delete removes the medicine, its doses and its notifications',
    () async {
      final store = await freshStore();
      final id = store.medicines[3].id;
      store.deleteMedicine(id);
      expect(store.medicines.any((m) => m.id == id), isFalse);
      expect(store.todaySchedule.any((d) => d.medicineId == id), isFalse);
      expect(
        store.notifications.any((n) => n.relatedMedicineId == id),
        isFalse,
      );
    },
  );

  test('adherence updates the stat for today\'s weekday', () async {
    final store = await freshStore();
    store.toggleDoseTaken(store.todaySchedule[1].id);
    final tue = store.adherenceStats.firstWhere((s) => s.dayShort == 'Tue');
    expect(tue.takenCount, 2);
    expect(tue.totalCount, 4);
  });

  test('changes persist across a restart', () async {
    final store = await freshStore();
    store.toggleDoseTaken(store.todaySchedule[1].id);
    final reopened = await reopen();
    expect(reopened.todaySchedule[1].isTaken, isTrue);
    expect(reopened.medicines[1].stockCount, 14);
  });

  test(
    'emptied and previously unsaved lists stay empty after reopening',
    () async {
      final store = await freshStore();
      for (final m in [...store.medicines]) {
        store.deleteMedicine(m.id);
      }
      final reopened = await reopen();
      expect(
        reopened.medicines,
        isEmpty,
        reason: 'Swift would have reseeded every collection here',
      );
      expect(
        reopened.familyMembers.map((member) => member.id),
        store.familyMembers.map((member) => member.id),
      );

      SharedPreferences.setMockInitialValues({AppStore.kFamily: '[]'});
      final partial = await reopen();
      expect(partial.familyMembers, isEmpty);
      expect(partial.medicines, isEmpty);
    },
  );

  test(
    'fix Q5(b): a new day resets taken doses and moves them to today',
    () async {
      final store = await freshStore();
      store.markAllDosesTaken();
      expect(store.todaySchedule.every((d) => d.isTaken), isTrue);

      clock = DateTime(2026, 10, 28, 7, 30);
      final nextDay = await reopen();
      expect(
        nextDay.todaySchedule.every((d) => !d.isTaken && d.takenAt == null),
        isTrue,
      );
      expect(nextDay.todaySchedule.map((d) => d.scheduledTime), [
        DateTime(2026, 10, 28, 8),
        DateTime(2026, 10, 28, 12, 30),
        DateTime(2026, 10, 28, 18),
        DateTime(2026, 10, 28, 21, 30),
      ]);
      final wed = nextDay.adherenceStats.firstWhere((s) => s.dayShort == 'Wed');
      expect((wed.takenCount, wed.totalCount), (0, 4));

      nextDay.toggleDoseTaken(nextDay.todaySchedule[0].id);
      nextDay.checkDayRollover(); // same day: no reset
      expect(nextDay.todaySchedule[0].isTaken, isTrue);
    },
  );

  test('addMedicine (DataStore.swift:325-364): medicine + one sorted dose, member count +1, persisted', () async {
    final store = await freshStore();
    final aaravBefore = store.familyMembers
        .firstWhere((m) => m.name == 'Aarav')
        .medicationsCount;

    store.addMedicine(
      name: 'Cetirizine',
      dosage: '10 mg',
      form: MedicineForm.syrup,
      quantity: 2,
      timing: MealTiming.beforeSleep,
      time: DateTime(2026, 10, 27, 10, 15),
      memberName: 'Aarav',
    );

    final med = store.medicines.last;
    expect(med.name, 'Cetirizine');
    expect(
      (med.stockCount, med.refillThreshold, med.quantityPerDose),
      (30, 5, 2),
    );
    expect(
      med.expiryDate,
      DateTime(2027, 10, 27, 14, 7),
      reason: '+12 months from now',
    );
    expect(med.batchNumber, matches(RegExp(r'^MR-[1-9]\d{3}$')));

    final dose = store.todaySchedule.firstWhere((d) => d.medicineId == med.id);
    expect(dose.medicineName, 'Cetirizine 10 mg');
    expect(dose.doseDescription, '2 syrup • Before sleep');
    expect(dose.quantityPerDose(), 2);
    expect(dose.assignedMemberName, 'Aarav');
    expect(store.todaySchedule.map((d) => d.timeString).toList(), [
      '08:00 AM',
      '10:15 AM',
      '12:30 PM',
      '06:00 PM',
      '09:30 PM',
    ], reason: 'sorted by time');

    expect(
      store.familyMembers.firstWhere((m) => m.name == 'Aarav').medicationsCount,
      aaravBefore + 1,
    );
    expect(
      store.adherenceStats.firstWhere((s) => s.dayShort == 'Tue').totalCount,
      5,
    );

    final reopened = await reopen();
    expect(reopened.medicines.map((m) => m.name), contains('Cetirizine'));
    expect(reopened.todaySchedule, hasLength(5));
  });

  test(
    'profile medicine counts survive deleting a same-name member’s medicine',
    () async {
      final store = await freshStore();
      final first = store.familyMembers.firstWhere((m) => m.name == 'Aarav');
      final second = store.addFamilyMember(
        name: first.name,
        relation: 'Brother',
        age: 12,
        condition: '',
        phone: '2025550104',
      );

      // Older profiles may carry a count that no longer matches their records.
      final firstLegacyCount = first.medicationsCount;
      expect(store.profileMedicines(first.id), isEmpty);
      store.addScheduledMedicine(
        name: 'Fictional count test',
        dosage: '1 mg',
        form: MedicineForm.tablet,
        quantity: 1,
        timing: MealTiming.afterFood,
        times: [DateTime(2026, 10, 27, 10), DateTime(2026, 10, 27, 18)],
        memberName: second.name,
        memberId: second.id,
      );
      final medicine = store.profileMedicines(second.id).single;
      expect(store.profileMedicines(first.id), isEmpty);
      expect(second.medicationsCount, 1);

      store.deleteMedicine(medicine.id);
      store.deleteMedicine(medicine.id);

      final reopened = await reopen();
      expect(reopened.profileMedicines(second.id), isEmpty);
      expect(
        reopened.todaySchedule.any((dose) => dose.medicineId == medicine.id),
        isFalse,
      );
      expect(
        reopened.familyMembers
            .firstWhere((m) => m.id == second.id)
            .medicationsCount,
        0,
      );
      expect(
        reopened.familyMembers
            .firstWhere((m) => m.id == first.id)
            .medicationsCount,
        firstLegacyCount,
      );
    },
  );
}
