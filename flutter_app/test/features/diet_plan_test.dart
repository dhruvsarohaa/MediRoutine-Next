import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/features/diet/diet_sheet.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/models/diet_plan.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';

Map<String, dynamic> planArgs({
  String who = 'Ayush',
  String title = 'Protein-rich plan',
}) => {
  'title': title,
  'member_name': who,
  'diet_type': 'eggetarian',
  'goal': 'more protein',
  'cuisine': 'North Indian',
  'likes': ['paneer', 'dal'],
  'dislikes': ['bitter gourd'],
  'allergies': ['Peanuts'],
  'meals': [
    {
      'name': 'Breakfast',
      'time': '08:00 AM',
      'items': ['2 boiled eggs', '1 multigrain roti'],
      'kcal': 320,
      'protein_g': 20,
    },
    {
      'name': 'Dinner',
      'time': '08:00 PM',
      'items': ['Dal (1 cup)', 'Paneer tikka (80 g)'],
      'kcal': 450,
      'protein_g': 30,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  late AgentTools tools;
  late DateTime now;

  setUp(() async {
    now = DateTime(2026, 10, 27, 14, 7);
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance(), clock: () => now)
      ..load(includeDemoData: true);
    tools = AgentTools(store);
  });

  test('saving a plan asks first, then stores it with estimates', () async {
    expect(tools.needsConfirmation('save_diet_plan'), isTrue);
    final ask = tools.confirmation('save_diet_plan', planArgs())!;
    expect(ask, contains('Protein-rich plan'));
    expect(ask, contains("Ayush's diet plan"));
    expect(ask, contains('about 770 kcal, estimated'));
    expect(
      tools.run('save_diet_plan', planArgs()),
      containsPair('status', 'saved'),
    );
    final plan = store.personalDietPlans.single;
    expect(plan.totalProteinG, 50);
    expect(plan.allergies, ['Peanuts']);
    // A new plan for the same person replaces the old one.
    tools.run('save_diet_plan', planArgs(title: 'Lighter plan'));
    expect(store.personalDietPlans.single.title, 'Lighter plan');
    // Kept after a restart.
    final again = AppStore(await SharedPreferences.getInstance())..load();
    expect(again.personalDietPlans.single.title, 'Lighter plan');
  });

  test('a plan without meals is refused without asking', () {
    final bad = planArgs()..['meals'] = [];
    expect(tools.confirmation('save_diet_plan', bad), isNull);
    expect(tools.run('save_diet_plan', bad), contains('error'));
    expect(store.personalDietPlans, isEmpty);
  });

  test('one meal can be changed, added or removed, in a plan or the sample', () {
    tools.run('save_diet_plan', planArgs());
    final id = store.personalDietPlans.single.id;
    final change = {
      'plan_id': id,
      'meal_name': 'dinner',
      'items': ['Moong dal khichdi'],
      'kcal': 350,
    };
    expect(
      tools.confirmation('update_diet_meal', change),
      contains('Moong dal khichdi'),
    );
    tools.run('update_diet_meal', change);
    final dinner = store.personalDietPlans.single.meals.firstWhere(
      (m) => m.name == 'Dinner',
    );
    expect(dinner.items, ['Moong dal khichdi']);
    expect(dinner.kcal, 350);
    expect(dinner.proteinG, 30); // not given: kept

    tools.run('update_diet_meal', {
      'plan_id': id,
      'meal_name': 'Evening snack',
      'items': ['Roasted chana'],
    });
    expect(store.personalDietPlans.single.meals.map((m) => m.name), [
      'Breakfast',
      'Dinner',
      'Evening snack',
    ]);
    tools.run('update_diet_meal', {
      'plan_id': id,
      'meal_name': 'Breakfast',
      'remove': true,
    });
    expect(store.personalDietPlans.single.meals.map((m) => m.name), [
      'Dinner',
      'Evening snack',
    ]);

    // The sample plan is editable too, and stays separate from personal plans.
    tools.run('update_diet_meal', {
      'plan_id': 'sample',
      'meal_name': 'Breakfast',
      'items': ['Poha with peas'],
    });
    expect(store.sampleDietPlan.meals.first.items, ['Poha with peas']);
    expect(store.personalDietPlans, hasLength(1));
  });

  test('the assistant can read the plans and the health profile', () {
    tools.run('save_diet_plan', planArgs());
    final plans = tools.run('get_diet_plans', {}) as Map;
    expect((plans['plans'] as List).single['title'], 'Protein-rich plan');
    expect((plans['sample'] as Map)['id'], 'sample');
    final profile = tools.run('get_health_profile', {}) as Map;
    expect(profile['name'], 'Ayush');
    expect(profile['allergies'], store.userAllergies);
    expect(tools.run('open_diet_plan', {}), {'status': 'opening'});
    expect(tools.openSheet, 'diet');
  });

  test('plans sync to the family, each person separately', () async {
    final cloud = FakeCloud();
    final syncA = FakeSyncService(cloud);
    final syncB = FakeSyncService(cloud);
    SharedPreferences.setMockInitialValues({});
    final a = AppStore(await SharedPreferences.getInstance())..load();
    await a.attachSync(syncA);
    final b = AppStore(await SharedPreferences.getInstance())..load();
    await b.attachSync(syncB);
    final code = await a.createFamily();
    await b.joinFamily(code);
    AgentTools(a).run('save_diet_plan', planArgs(who: 'Ayush'));
    AgentTools(b)
        .run('save_diet_plan', planArgs(who: 'Madhav', title: 'Madhav plan'));
    for (final s in [a, b]) {
      expect(s.personalDietPlans.map((p) => p.memberName).toSet(), {
        'Ayush',
        'Madhav',
      });
    }
  });

  group('Diet Plan screen', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppStore>.value(
          value: store,
          child: const MaterialApp(home: Scaffold(body: DietPlanSheet())),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'without a plan: Your plan opens and samples require an explicit tap',
      (tester) async {
        await pump(tester);
        final sampleCondition = find.byKey(const Key('diet-condition-0'));
        expect(sampleCondition, findsNothing);
        expect(find.text('No personal plan yet'), findsOneWidget);
        expect(find.byKey(const Key('diet-ask-voice')), findsOneWidget);
        expect(
          find.text('${PersonalDietPlan.safetyNote} (medical review)'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('diet-tab-1')));
        await tester.pumpAndSettle();
        expect(sampleCondition, findsOneWidget);
        expect(find.byKey(const Key('diet-water-total')), findsNothing);
      },
    );

    testWidgets(
      'water persists after closing and reopening Diet and starts at zero the next day',
      (tester) async {
        await pump(tester);
        expect(find.text('0 mL'), findsOneWidget);
        final log = find.byKey(const Key('diet-log-water'));
        await tester.tap(log);
        await tester.tap(log);
        await tester.pumpAndSettle();
        expect(find.text('500 mL'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        store = AppStore(
          await SharedPreferences.getInstance(),
          clock: () => now,
        )..load();
        await pump(tester);
        expect(find.text('500 mL'), findsOneWidget);
        now = DateTime(2026, 10, 28);
        await tester.pumpWidget(const SizedBox.shrink());
        await pump(tester);
        expect(find.text('0 mL'), findsOneWidget);
        await tester.tap(log);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('diet-water-total')), findsOneWidget);
        expect(store.waterLoggedTodayMl, 250);
      },
    );

    testWidgets('with a plan: Your plan opens first with meals and estimates', (
      tester,
    ) async {
      tools.run('save_diet_plan', planArgs());
      await pump(tester);
      expect(find.byKey(const Key('diet-plan-title')), findsOneWidget);
      expect(find.text('Protein-rich plan'), findsOneWidget);
      expect(find.text('~770'), findsOneWidget);
      expect(find.text('~50 g'), findsOneWidget);
      expect(find.text('2 boiled eggs'), findsOneWidget);
      expect(
        find.text('Allergies: Peanuts', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('${PersonalDietPlan.safetyNote} (medical review)'),
        findsOneWidget,
      );
    });

    testWidgets('an edited sample shows its new meals', (tester) async {
      tools.run('update_diet_meal', {
        'plan_id': 'sample',
        'meal_name': 'Breakfast',
        'items': ['Poha with peas'],
      });
      await pump(tester);
      await tester.tap(find.byKey(const Key('diet-tab-1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('CHANGED WITH ASK VOICE'), findsOneWidget);
      expect(find.text('Poha with peas'), findsOneWidget);
    });
  });
}
