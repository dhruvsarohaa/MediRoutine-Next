import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/models/app_language.dart';
import 'package:mediroutine/models/medical_document.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/models/vital.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:mediroutine/store/seed_insurance.dart';
import 'package:mediroutine/store/signatures.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStore store;
  late DateTime clock;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clock = DateTime(2026, 10, 27, 14, 7);
    store = AppStore(await SharedPreferences.getInstance(), clock: () => clock)
      ..load(includeDemoData: true);
    store.addMedicalDocument(
      MedicalDocument(
        title: 'Saved report',
        category: DocumentCategory.labReport,
        doctorOrLabName: 'Test lab',
        summary: 'Saved details',
      ),
    );
  });

  /// Runs [change] and returns whether (home, schedule screen, vault) signatures moved.
  ({bool home, bool schedule, bool vault}) moved(void Function() change) {
    final home = store.homeSignature;
    final schedule = store.scheduleScreenSignature;
    final vault = store.vaultSignature;
    change();
    return (
      home: store.homeSignature != home,
      schedule: store.scheduleScreenSignature != schedule,
      vault: store.vaultSignature != vault,
    );
  }

  test('a signature is stable while nothing changes', () {
    expect(store.homeSignature, store.homeSignature);
    expect(store.scheduleScreenSignature, store.scheduleScreenSignature);
    expect(store.vaultSignature, store.vaultSignature);
  });

  group('changes the screens show move their signature', () {
    test('toggling a dose (Home + Schedule, not Vault)', () {
      final id = store.todaySchedule.first.id;
      final m = moved(() => store.toggleDoseTaken(id));
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
      expect(m.vault, isFalse);
      // and back again
      final back = moved(() => store.toggleDoseTaken(id));
      expect(back.home, isTrue);
      expect(back.schedule, isTrue);
    });

    test('refilling stock', () {
      final id = store.medicines.first.id;
      final m = moved(() => store.refillMedicine(id));
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
      expect(m.vault, isFalse);
    });

    test('deleting a medicine', () {
      final id = store.medicines.first.id;
      final m = moved(() => store.deleteMedicine(id));
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
    });

    test('adding a medicine', () {
      final m = moved(
        () => store.addMedicine(
          name: 'Zinc',
          dosage: '50 mg',
          form: MedicineForm.tablet,
          quantity: 1,
          timing: MealTiming.afterFood,
          time: DateTime(2026, 10, 27, 20),
          memberName: 'Ayush',
        ),
      );
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
    });

    test('language change', () {
      final next = store.currentLanguage == AppLanguage.hindi
          ? AppLanguage.english
          : AppLanguage.hindi;
      final m = moved(() => store.currentLanguage = next);
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
    });

    test('user name (Home only)', () {
      final m = moved(() => store.userName = 'Someone Else');
      expect(m.home, isTrue);
      expect(m.schedule, isFalse);
    });

    test('unread notification count (Home only)', () {
      final m = moved(() => store.markNotificationsSeen());
      expect(store.unreadNotificationsCount, 0);
      expect(m.home, isTrue);
      expect(m.schedule, isFalse);
    });

    test('adding a document (Home count + Vault)', () {
      final m = moved(
        () => store.addMedicalDocument(
          MedicalDocument(
            title: 'Blood test',
            category: DocumentCategory.labReport,
            doctorOrLabName: 'Lab',
            summary: 'Summary',
          ),
        ),
      );
      expect(m.home, isTrue);
      expect(m.vault, isTrue);
      expect(m.schedule, isFalse);
    });

    test('editing a document in place (Vault)', () {
      final doc = store.medicalDocuments.first;
      final m = moved(() {
        doc.title = '${doc.title} (edited)';
      });
      expect(m.vault, isTrue);
      final flag = moved(() {
        doc.isFlaggedForDoctorShift = !doc.isFlaggedForDoctorShift;
      });
      expect(flag.vault, isTrue);
      final metric = moved(() {
        doc.keyMetrics['New metric'] = '1';
      });
      expect(metric.vault, isTrue);
    });

    test('adding a family member (Home count + Schedule names)', () {
      final m = moved(
        () => store.addFamilyMember(
          name: 'Asha',
          relation: 'Mother',
          age: 50,
          condition: 'General',
          phone: '123',
        ),
      );
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
      expect(m.vault, isFalse);
    });

    test('adding an insurance policy (Home count)', () {
      final m = moved(
        () => store.addInsurancePolicy(seedInsurancePolicies(clock).first),
      );
      expect(m.home, isTrue);
      expect(m.vault, isFalse);
    });

    test('the clock moving to another hour', () {
      final m = moved(() => clock = clock.add(const Duration(hours: 1)));
      expect(m.home, isTrue);
      expect(m.schedule, isTrue);
    });
  });

  group('unrelated changes leave the signatures alone', () {
    test('a new vital reading', () {
      final m = moved(
        () => store.addVital(type: VitalType.heartRate, value: 90),
      );
      expect(m.home, isFalse);
      expect(m.schedule, isFalse);
      expect(m.vault, isFalse);
    });

    test('changing the selected tab', () {
      final m = moved(() => store.selectedTab = 3);
      expect(m.home, isFalse);
      expect(m.schedule, isFalse);
      expect(m.vault, isFalse);
    });

    test('the clock moving within the same hour', () {
      final m = moved(() => clock = clock.add(const Duration(minutes: 20)));
      expect(m.home, isFalse);
      expect(m.schedule, isFalse);
    });
  });
}
