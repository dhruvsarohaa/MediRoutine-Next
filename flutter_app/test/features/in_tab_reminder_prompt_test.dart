import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/platform/reminders.dart';
import 'package:mediroutine/features/notifications/in_tab_reminder_prompt.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
  }

  Future<void> openPrompt(WidgetTester tester, AppStore store) async {
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showInTabReminderPrompt(
                  context,
                  ReminderRequest(
                    id: 1,
                    doseId: store.todaySchedule
                        .firstWhere((d) => !d.isTaken)
                        .id,
                    medicineId: store.todaySchedule
                        .firstWhere((d) => !d.isTaken)
                        .medicineId,
                    medicineName: 'Paracetamol',
                    title: 'Medicine Due Now',
                    body: 'Test reminder.',
                    hour: 8,
                    minute: 0,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('web prompt Taken applies the action and closes', (tester) async {
    final store = await freshStore();
    final dose = store.todaySchedule.firstWhere((d) => !d.isTaken);
    await openPrompt(tester, store);
    await tester.tap(find.text('Taken'));
    await tester.pumpAndSettle();
    expect(dose.isTaken, isTrue);
    expect(find.text('MEDICINE REMINDER'), findsNothing);
  });

  testWidgets('web prompt Skip records the action and closes', (tester) async {
    final store = await freshStore();
    final dose = store.todaySchedule.firstWhere((d) => !d.isTaken);
    await openPrompt(tester, store);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(dose.isTaken, isFalse);
    expect(
      store.notifications.first.title,
      'Dose Skipped: ${dose.medicineName}',
    );
    expect(find.text('MEDICINE REMINDER'), findsNothing);
  });
}
