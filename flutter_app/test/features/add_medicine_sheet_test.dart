import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/features/schedule/schedule_screen.dart';
import 'package:mediroutine/models/dose_recurrence.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppStore store;

  Future<void> openSheet(
    WidgetTester tester, {
    Future<void> Function()? beforeOpen,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    tester.view.physicalSize = const Size(390 * 3, 1800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: const MaterialApp(home: ScheduleScreen()),
      ),
    );
    await beforeOpen?.call();
    await tester.ensureVisible(find.byKey(const Key('schedule-add-medicine')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('schedule-add-medicine')));
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('opens with the iOS defaults', (tester) async {
    await openSheet(tester);
    expect(find.text('Add Medicine'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Quick & Easy Medicine Setup'), findsOneWidget);
    expect(find.text('500 mg'), findsOneWidget);
    expect(find.text('1 tablet'), findsOneWidget);
    expect(find.text('After food'), findsOneWidget);
    expect(find.text('Daily'), findsOneWidget);
    expect(find.text('2:07 PM'), findsOneWidget);
    for (final m in ['Rohan', 'Sunita', 'Ayush', 'Aarav']) {
      expect(find.byKey(Key('assign-$m')), findsOneWidget);
    }
  });

  testWidgets(
    'Save is disabled until a name is entered (spaces do not count)',
    (tester) async {
      await openSheet(tester);
      final before = store.medicines.length;

      await tapVisible(tester, find.byKey(const Key('add-med-save')));
      expect(store.medicines.length, before);

      await tester.enterText(find.byKey(const Key('add-med-name')), '   ');
      await tapVisible(tester, find.byKey(const Key('add-med-save')));
      expect(store.medicines.length, before);
    },
  );

  testWidgets('stepper is limited to 1...10 and follows the form', (
    tester,
  ) async {
    await openSheet(tester);
    await tapVisible(tester, find.byKey(const Key('stepper-minus')));
    expect(find.text('1 tablet'), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byKey(const Key('stepper-plus')));
    }
    await tester.pump();
    expect(find.text('10 tablet'), findsOneWidget);

    await tapVisible(tester, find.byKey(const Key('form-capsule')));
    expect(find.text('10 capsule'), findsOneWidget);
  });

  testWidgets(
    'full flow: chip, dosage, form, timing, member -> new dose on Schedule',
    (tester) async {
      await openSheet(tester);

      await tapVisible(tester, find.byKey(const Key('popular-Cetirizine')));
      await tapVisible(tester, find.byKey(const Key('add-med-dosage')));
      await tester.tap(find.text('10 mg').last);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('stepper-plus')));
      await tapVisible(tester, find.byKey(const Key('form-drops')));
      await tapVisible(tester, find.byKey(const Key('add-med-timing')));
      await tester.tap(find.text('Before sleep').last);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('assign-Sunita')));

      await tapVisible(tester, find.byKey(const Key('add-med-save')));

      final med = store.medicines.last;
      expect(
        (
          med.name,
          med.dosage,
          med.form,
          med.quantityPerDose,
          med.timing,
          med.assignedMemberName,
        ),
        (
          'Cetirizine',
          '10 mg',
          MedicineForm.drops,
          2,
          MealTiming.beforeSleep,
          'Sunita',
        ),
      );
      expect(find.text('Add Medicine'), findsNothing, reason: 'sheet closed');
      expect(find.text('Cetirizine 10 mg'), findsOneWidget);
      expect(find.text('5 scheduled'), findsOneWidget);
    },
  );

  testWidgets(
    'saving reveals the new dose on its next day under the selected profile',
    (tester) async {
      await openSheet(
        tester,
        beforeOpen: () async {
          await tapVisible(tester, find.byKey(const Key('member-chip-Rohan')));
          await tapVisible(tester, find.byKey(const Key('day-chip-Wed')));
          await tester.enterText(
            find.byKey(const Key('schedule-search')),
            'Metformin',
          );
          await tester.pumpAndSettle();
        },
      );
      await tester.enterText(
        find.byKey(const Key('add-med-name')),
        'QA weekly',
      );
      await tapVisible(tester, find.byKey(const Key('add-med-repeat')));
      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('add-med-weekday-5')));
      await tapVisible(tester, find.byKey(const Key('add-med-save')));

      expect(store.medicines.last.assignedMemberName, 'Rohan');
      expect(find.text('Fri, 30 Oct 2026'), findsOneWidget);
      expect(find.text('QA weekly 500 mg').hitTestable(), findsOneWidget);
      expect(find.text('2 scheduled'), findsOneWidget);
    },
  );

  testWidgets('Cancel closes without saving', (tester) async {
    await openSheet(tester);
    final before = store.medicines.length;
    await tester.enterText(find.byKey(const Key('add-med-name')), 'Ibuprofen');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.medicines.length, before);
    expect(find.text('Quick & Easy Medicine Setup'), findsNothing);
  });

  for (final repeat in [
    DoseRepeat.alternateDays,
    DoseRepeat.weekly,
    DoseRepeat.specificDays,
  ]) {
    testWidgets('saves the ${repeat.label} repeat option', (tester) async {
      await openSheet(tester);
      final before = store.medicines.length;
      await tester.enterText(
        find.byKey(const Key('add-med-name')),
        'QA medicine',
      );
      await tapVisible(tester, find.byKey(const Key('add-med-repeat')));
      await tester.tap(find.text(repeat.label));
      await tester.pumpAndSettle();

      if (repeat == DoseRepeat.specificDays) {
        await tapVisible(tester, find.byKey(const Key('add-med-save')));
        expect(store.medicines, hasLength(before));
        await tapVisible(tester, find.byKey(const Key('add-med-weekday-2')));
      }
      if (repeat == DoseRepeat.weekly || repeat == DoseRepeat.specificDays) {
        await tapVisible(tester, find.byKey(const Key('add-med-weekday-5')));
      }
      await tapVisible(tester, find.byKey(const Key('add-med-save')));
      expect(store.medicines, hasLength(before + 1));
      final med = store.medicines.last;
      final reloaded = AppStore(
        await SharedPreferences.getInstance(),
        clock: () => store.now,
      )..load();
      final rule = reloaded.scheduledDoseSlots
          .singleWhere((d) => d.medicineId == med.id)
          .recurrence;
      expect(rule.repeat, repeat);
      expect(rule.startDate, DateTime(2026, 10, 27));
      expect(rule.weekdays, switch (repeat) {
        DoseRepeat.weekly => [DateTime.friday],
        DoseRepeat.specificDays => [DateTime.tuesday, DateTime.friday],
        _ => isEmpty,
      });
      expect(rule.includes(DateTime(2026, 10, 28)), isFalse);
      expect(
        rule.includes(
          DateTime(2026, 10, repeat == DoseRepeat.alternateDays ? 29 : 30),
        ),
        isTrue,
      );
    });
  }
}
