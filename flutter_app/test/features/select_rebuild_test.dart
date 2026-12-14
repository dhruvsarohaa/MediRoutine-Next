import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/features/home/home_screen.dart';
import 'package:mediroutine/features/schedule/schedule_screen.dart';
import 'package:mediroutine/features/vault/vault_screen.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/medical_document.dart';
import 'package:mediroutine/models/vital.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Home, Schedule and Vault subscribe to a signature of what they show (`store/signatures.dart`)
/// instead of the whole store. These tests prove two things: a change that is not on the screen does
/// not rebuild it, and a change that is on the screen still shows up.
void main() {
  late AppStore store;

  Future<void> pumpApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediRoutineApp(
        store: store,
        api: ApiClient(baseUrl: 'http://localhost:8000'),
        launch: const LaunchOptions(noSplash: true),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Home', () {
    testWidgets('an unrelated change does not rebuild it', (tester) async {
      await pumpApp(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      final before = debugHomeBuilds;
      // A vital is not part of the Home signature (the heartbeat card watches the heart rate itself);
      // a blood-pressure reading changes nothing Home shows.
      store.addVital(type: VitalType.bloodPressure, value: 118, secondary: 76);
      await tester.pump();
      expect(debugHomeBuilds, before);
      // The tab selection is read by the shell only.
      store.selectedTab = 0;
      await tester.pump();
      expect(debugHomeBuilds, before);
    });

    testWidgets('a dose taken still updates the progress text', (tester) async {
      await pumpApp(tester);
      final before = debugHomeBuilds;
      expect(find.text('1 of 3 completed'), findsOneWidget);
      store.toggleDoseTaken(store.myDoses.lastWhere((d) => !d.isTaken).id);
      await tester.pumpAndSettle();
      expect(debugHomeBuilds, greaterThan(before));
      expect(find.text('2 of 3 completed'), findsOneWidget);
    });

    testWidgets('the bell badge follows the unread count', (tester) async {
      await pumpApp(tester);
      Finder badge(String n) => find.descendant(
        of: find.byKey(const Key('home-bell-badge')),
        matching: find.text(n),
      );
      expect(badge('3'), findsOneWidget);
      store.unreadNotificationsCount = 5;
      store.notifyListeners();
      await tester.pump();
      expect(badge('5'), findsOneWidget);
      expect(badge('3'), findsNothing);
    });

    testWidgets('adding a document updates the Med Vault tile', (tester) async {
      await pumpApp(tester);
      expect(find.text('0 Records'), findsOneWidget);
      store.addMedicalDocument(
        MedicalDocument(
          title: 'Chest X-ray',
          category: DocumentCategory.diagnosticScan,
          doctorOrLabName: 'Radiology',
          summary: 'Clear',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 Records'), findsOneWidget);
    });

    testWidgets('the heartbeat card still follows a new heart rate', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.text('No reading'), findsOneWidget);
      store.addVital(type: VitalType.heartRate, value: 88);
      await tester.pump();
      expect(find.text('88'), findsOneWidget);
      expect(find.text('No reading'), findsNothing);
      store.addVital(type: VitalType.heartRate, value: 82);
      await tester.pump();
      expect(find.text('82'), findsOneWidget);
      expect(find.text('88'), findsNothing);
    });
  });

  group('Schedule', () {
    testWidgets('unrelated changes do not rebuild it; doses still update', (
      tester,
    ) async {
      await pumpApp(tester);
      store.selectedTab = 1;
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleScreen), findsOneWidget);
      expect(find.text('4 scheduled'), findsOneWidget);

      final before = debugScheduleBuilds;
      store.addVital(type: VitalType.heartRate, value: 90);
      store.markNotificationsSeen();
      await tester.pump();
      expect(
        debugScheduleBuilds,
        before,
        reason: 'vital / unread are not shown here',
      );

      store.deleteMedicine(store.medicines.first.id);
      await tester.pumpAndSettle();
      expect(debugScheduleBuilds, greaterThan(before));
      expect(find.text('4 scheduled'), findsNothing);
    });
  });

  group('Vault', () {
    testWidgets('unrelated changes do not rebuild it; documents still update', (
      tester,
    ) async {
      await pumpApp(tester);
      store.selectedTab = 3;
      await tester.pumpAndSettle();
      expect(find.byType(VaultScreen), findsOneWidget);
      expect(find.text('Chest X-ray'), findsNothing);

      final before = debugVaultBuilds;
      store.toggleDoseTaken(store.todaySchedule.first.id);
      store.addVital(type: VitalType.heartRate, value: 90);
      await tester.pump();
      expect(
        debugVaultBuilds,
        before,
        reason: 'doses / vitals are not shown here',
      );

      store.addMedicalDocument(
        MedicalDocument(
          title: 'Chest X-ray',
          category: DocumentCategory.diagnosticScan,
          doctorOrLabName: 'Radiology',
          summary: 'Clear',
        ),
      );
      await tester.pumpAndSettle();
      expect(debugVaultBuilds, greaterThan(before));
      expect(find.text('Chest X-ray'), findsOneWidget);
    });
  });
}
