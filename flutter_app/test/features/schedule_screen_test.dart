import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/features/schedule/schedule_screen.dart';
import 'package:mediroutine/features/shell/main_shell.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/models/dose_recurrence.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_reminder_service.dart';

void main() {
  late AppStore store;

  Future<void> pumpSchedule(
    WidgetTester tester, {
    FakeReminderService? reminders,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    if (reminders != null) await store.attachReminders(reminders);
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: const MaterialApp(home: ScheduleScreen()),
      ),
    );
  }

  testWidgets('shows the seeded doses like the iOS screenshot', (tester) async {
    await pumpSchedule(tester);

    expect(find.text('Medicine Schedule'), findsOneWidget);
    expect(find.text('Tue, 27 Oct 2026'), findsOneWidget);
    expect(find.text('4 scheduled'), findsOneWidget);
    for (final name in [
      'Paracetamol 500 mg',
      'Vitamin D3 1000 IU',
      'Atorvastatin 10 mg',
      'Metformin 500 mg',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('(Rohan)'), findsOneWidget);
    // Paracetamol (expires in 7 days) and Metformin (stock 4) carry the alert dot.
    expect(find.byKey(const Key('dose-alert-dot')), findsNWidgets(2));
  });

  testWidgets('member filter and search narrow the list; empty state shows', (
    tester,
  ) async {
    await pumpSchedule(tester);

    await tester.tap(find.byKey(const Key('member-chip-Rohan')));
    await tester.pump();
    expect(find.text('1 scheduled'), findsOneWidget);
    expect(find.text('Metformin 500 mg'), findsOneWidget);

    await tester.tap(find.byKey(const Key('member-chip-All')));
    await tester.enterText(find.byKey(const Key('schedule-search')), 'capsule');
    await tester.pump();
    expect(find.text('1 scheduled'), findsOneWidget);
    expect(find.text('Vitamin D3 1000 IU'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('schedule-search')), 'zzz');
    await tester.pump();
    expect(find.text('No medications match your filter.'), findsOneWidget);
  });

  testWidgets(
    'Ask Voice opens the normal Schedule filtered to the requested profile',
    (tester) async {
      await pumpSchedule(tester);
      final rohan = store.familyMembers.firstWhere(
        (member) => member.name == 'Rohan',
      );
      final tools = AgentTools(store);
      expect(
        tools.run('open_medicine_schedule', {
          'member_id': rohan.id,
          'query': 'Metformin',
        }),
        containsPair('status', 'opened'),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: store,
          child: const MaterialApp(home: MainShell()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 scheduled'), findsOneWidget);
      expect(find.text('Metformin 500 mg'), findsOneWidget);
      expect(find.text('Vitamin D3 1000 IU'), findsNothing);
      expect(find.text('Metformin'), findsOneWidget);
      expect(
        tools.run('open_screen', {'screen': 'reminder_settings'}),
        containsPair('status', 'opening'),
      );
      expect(tools.openSheet, 'reminder_settings');
    },
  );

  testWidgets('weekday previews show the matching date and due medicines', (
    tester,
  ) async {
    await pumpSchedule(tester);
    store.addMedicine(
      name: 'QA alternate',
      dosage: '1 mg',
      form: MedicineForm.tablet,
      quantity: 1,
      timing: MealTiming.afterFood,
      time: store.now,
      memberName: store.userName,
      repeat: DoseRepeat.alternateDays,
    );
    await tester.pump();
    expect(find.text('QA alternate 1 mg'), findsOneWidget);
    final stock = store.medicines.last.stockCount;

    await tester.tap(find.byKey(const Key('day-chip-Wed')));
    await tester.pump();
    expect(find.text('Wed, 28 Oct 2026'), findsOneWidget);
    expect(find.text('4 scheduled'), findsOneWidget);
    expect(find.text('QA alternate 1 mg'), findsNothing);
    expect(find.text('Take All'), findsNothing);

    await tester.tap(find.byKey(const Key('day-chip-Thu')));
    await tester.pump();
    expect(find.text('Thu, 29 Oct 2026'), findsOneWidget);
    expect(find.text('QA alternate 1 mg'), findsOneWidget);
    final dose = store.scheduledDoseSlots.lastWhere(
      (d) => d.medicineId == store.medicines.last.id,
    );
    await tester.tap(find.byKey(Key('toggle-${dose.id}')));
    await tester.pump();
    expect(dose.isTaken, isFalse);
    expect(store.medicines.last.stockCount, stock);
  });

  testWidgets('Test Push forwards a safe reminder to the platform service', (
    tester,
  ) async {
    final reminders = FakeReminderService();
    await pumpSchedule(tester, reminders: reminders);
    await tester.tap(find.text('Test Push'));
    await tester.pumpAndSettle();
    expect(reminders.tests, hasLength(1));
    expect(reminders.tests.single.body, contains('This is a test reminder.'));
  });

  testWidgets(
    'tapping the check toggles the dose and Take All marks everything',
    (tester) async {
      await pumpSchedule(tester);
      final vitD = store.todaySchedule[1];

      await tester.tap(find.byKey(Key('toggle-${vitD.id}')));
      await tester.pump();
      expect(vitD.isTaken, isTrue);

      await tester.tap(find.text('Take All'));
      await tester.pump();
      expect(store.todaySchedule.every((d) => d.isTaken), isTrue);
    },
  );
}
