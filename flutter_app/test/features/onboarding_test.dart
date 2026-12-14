import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/features/onboarding/onboarding_screen.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';

void main() {
  late AppStore store;

  Future<void> pump(WidgetTester tester, {VoidCallback? onDone}) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStore>.value(
        value: store,
        child: MaterialApp(home: OnboardingScreen(onDone: onDone ?? () {})),
      ),
    );
  }

  Future<void> tapContinue(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('onboarding-continue')));
    await tester.tap(find.byKey(const Key('onboarding-continue')));
    await tester.pump();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
  });

  testWidgets('name and a real age are needed', (tester) async {
    var done = false;
    await pump(tester, onDone: () => done = true);
    await tapContinue(tester);
    expect(find.text('Please enter your name.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('onboarding-name')), 'Sarita');
    await tester.enterText(find.byKey(const Key('onboarding-age')), '400');
    await tapContinue(tester);
    expect(find.text('Please enter your age (1 to 120).'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('onboarding-age')), '52');
    await tapContinue(tester);
    expect(find.text('Please enter a valid email address.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('onboarding-email')),
      'sarita@example.com',
    );
    await tester.enterText(find.byKey(const Key('onboarding-phone')), '12345');
    await tapContinue(tester);
    expect(
      find.text('Please enter a valid phone number (10 digits).'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('onboarding-phone')),
      '9876501234',
    );
    await tester.enterText(find.byKey(const Key('onboarding-height')), '9');
    await tapContinue(tester);
    expect(find.byKey(const Key('onboarding-error')), findsOneWidget);
    expect(done, isFalse);
    expect(store.onboarded, isFalse);
  });

  testWidgets('the sample person becomes this person, with their medicines', (
    tester,
  ) async {
    var done = false;
    await pump(tester, onDone: () => done = true);
    await tester.enterText(find.byKey(const Key('onboarding-name')), 'Sarita');
    await tester.enterText(find.byKey(const Key('onboarding-age')), '52');
    await tester.enterText(find.byKey(const Key('onboarding-height')), '158');
    await tester.enterText(find.byKey(const Key('onboarding-weight')), '64');
    await tester.enterText(
      find.byKey(const Key('onboarding-email')),
      'sarita@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('onboarding-phone')),
      '+91 98765 01234',
    );
    await tester.ensureVisible(find.byKey(const Key('onboarding-blood-B+')));
    await tester.tap(find.byKey(const Key('onboarding-blood-B+')));
    await tester.ensureVisible(
      find.byKey(const Key('onboarding-issue-Diabetes')),
    );
    await tester.tap(find.byKey(const Key('onboarding-issue-Diabetes')));
    await tester.tap(find.byKey(const Key('onboarding-issue-High BP')));
    await tester.enterText(
      find.byKey(const Key('onboarding-allergies')),
      'Sulfa',
    );
    await tapContinue(tester);
    expect(done, isTrue);
    expect(store.onboarded, isTrue);
    expect(store.userName, 'Sarita');
    expect(store.userAge, 52);
    expect(store.userHeightCm, 158);
    expect(store.userWeightKg, 64);
    expect(store.userConditions, ['Diabetes', 'High BP']);
    expect(store.userAllergies, 'Sulfa');
    expect(store.userEmail, 'sarita@example.com');
    expect(store.userPhone, '+91 98765 01234');
    expect(store.userBloodGroup, 'B+');
    final me = store.familyMembers.firstWhere((m) => m.relation == 'You');
    expect(me.name, 'Sarita');
    expect(me.age, 52);
    expect(me.primaryCondition, 'Diabetes, High BP');
    expect(me.phoneNumber, '+91 98765 01234');
    expect(store.familyMembers.any((m) => m.name == 'Ayush'), isFalse);
    // The sample person's medicines are now hers; Rohan's stay his.
    expect(store.myDoses, hasLength(3));
    expect(
      store.todaySchedule.where((d) => d.assignedMemberName == 'Rohan'),
      hasLength(1),
    );
    // Kept after a restart.
    final reopened = AppStore(await SharedPreferences.getInstance())..load();
    expect(reopened.onboarded, isTrue);
    expect(reopened.userName, 'Sarita');
    expect(reopened.userConditions, ['Diabetes', 'High BP']);
    expect(reopened.userPhone, '+91 98765 01234');
    expect(reopened.userBloodGroup, 'B+');
  });

  test(
    'in a family, onboarding adds this person and leaves others alone',
    () async {
      await store.attachSync(FakeSyncService(FakeCloud()));
      await store.createFamily();
      store.completeOnboarding(
        name: 'Madhav',
        age: 30,
        conditions: const ['Asthma'],
      );
      // The other phone's person is untouched.
      expect(
        store.familyMembers.firstWhere((m) => m.name == 'Ayush').relation,
        'You',
      );
      final madhav = store.familyMembers.firstWhere((m) => m.name == 'Madhav');
      expect(madhav.age, 30);
      expect(madhav.primaryCondition, 'Asthma');
      expect(store.myDoses, isEmpty); // Ayush's medicines are not Madhav's
    },
  );

  test('Home counts only the doses of this phone\'s person', () {
    expect(store.myDoses.map((d) => d.assignedMemberName).toSet(), {'Ayush'});
    expect(store.myNextDose()?.medicineName, 'Vitamin D3 1000 IU');
  });
}
