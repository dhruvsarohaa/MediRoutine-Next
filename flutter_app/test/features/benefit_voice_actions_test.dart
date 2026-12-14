import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/diet_plan.dart';
import 'package:mediroutine/models/insurance_policy.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';
import 'voice_agent_test.dart' show answer, calls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  late AgentTools tools;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = AppStore(prefs)..load(includeDemoData: true);
    tools = AgentTools(store);
  });

  Future<Map<String, Object?>> act(
    String tool,
    Map<String, dynamic> args,
    String question, {
    Future<bool> Function(String)? confirm,
  }) => tools.runBenefitAction(
    tool,
    args,
    question: question,
    confirm: confirm ?? (_) async => true,
    isCurrent: () => true,
  );

  const policy = {
    'operation': 'add',
    'insurer': 'Example Health',
    'number': 'MED-AX19',
    'holder': 'Anika Rao',
    'plan': 'Comprehensive Cover',
  };
  const addPolicy =
      'Add Example Health policy MED-AX19 for Anika Rao, Comprehensive Cover.';

  test('saves a complete confirmed policy once and opens a review form for missing fields', () async {
    expect(
      await act(
        'insurance_policy',
        policy,
        addPolicy,
        confirm: (_) async => false,
      ),
      {'status': 'cancelled'},
    );
    expect(store.insurancePolicies, isEmpty);
    expect(
      await act('insurance_policy', policy, 'Add a policy from Example Health'),
      contains('status'),
    );
    expect(tools.benefitRequest?.panel, BenefitVoicePanel.addPolicy);
    expect(tools.benefitRequest?.policy, {'insurer': 'Example Health'});
    expect(store.insurancePolicies, isEmpty);
    final saved = await act('insurance_policy', policy, addPolicy);
    expect(saved, {'status': 'done'});
    expect(await act('insurance_policy', policy, addPolicy), contains('error'));
    final restored = AppStore(prefs)..load();
    expect(restored.insurancePolicies.single.policyNumber, 'MED-AX19');
    expect(restored.insurancePolicies.single.policyHolderName, 'Anika Rao');
  });

  test('saved policy matching verifies the entire number and never guesses from an ambiguous insurer', () async {
    await act('insurance_policy', policy, addPolicy);
    final other = HealthInsurancePolicy.reference(
      insurer: 'Example Health',
      number: 'MED-AX19-B',
      holder: 'Asha Rao',
    );
    store.addInsurancePolicy(other);
    expect(
      await act('insurance_policy', {
        'operation': 'remove',
        'number': 'MED-AX19',
      }, 'Remove saved policy MED-AX19-B'),
      contains('error'),
    );
    expect(
      await act('insurance_policy', {
        'operation': 'remove',
        'insurer': 'Example Health',
      }, 'Remove my Example Health policy'),
      contains('error'),
    );
    await act('insurance_policy', {
      'operation': 'open',
      'number': 'MED-AX19-B',
    }, 'Open policy MED-AX19-B');
    expect(tools.benefitRequest?.id, other.id);
    expect(
      await act('insurance_policy', {
        'operation': 'remove',
        'number': 'MED-AX19-B',
      }, 'Remove saved policy MED-AX19-B'),
      {'status': 'done'},
    );
    expect(store.insurancePolicies.single.policyNumber, 'MED-AX19');
  });

  const quoteQuestion =
      'Compare annual quotes for age 40, family floater, two adults and one child: Care Supreme at ₹19,000 and Optima Secure at ₹22,000. Budget ₹20,000.';
  const quotes = <String, dynamic>{
    'floater': true,
    'age': 40,
    'adults': 2,
    'children': 1,
    'budget': 20000,
    'quotes': [
      {'plan': 'Care Supreme', 'annual': 19000},
      {'plan': 'my: Optima Secure', 'annual': 22000},
    ],
  };

  test('keeps annual quotes on their named plans and checks that the budget was stated', () async {
    expect(
      await act('compare_insurance', quotes, quoteQuestion),
      contains('status'),
    );
    expect(tools.benefitRequest?.comparison?.quotes, {
      'Care Supreme': 19000,
      'my: Optima Secure': 22000,
    });
    expect(tools.benefitRequest?.comparison?.budget, 20000);
    expect(
      await act('compare_insurance', {
        ...quotes,
        'budget': 19000,
      }, quoteQuestion),
      contains('error'),
    );
    expect(
      await act('compare_insurance', {
        ...quotes,
        'quotes': [
          {'plan': 'Care Supreme', 'annual': 22000},
          {'plan': 'my: Optima Secure', 'annual': 19000},
        ],
      }, quoteQuestion),
      contains('error'),
    );
    expect(
      await act(
        'compare_insurance',
        quotes,
        quoteQuestion.replaceFirst('annual', 'monthly'),
      ),
      contains('error'),
    );
  });

  test('opens a recognized official scheme and filters the savings guide using the spoken term', () async {
    await act('govt_scheme', {
      'name': 'AB-PMJAY',
    }, 'Open Ayushman card coverage');
    expect(tools.benefitRequest?.id, 'AB-PMJAY');
    expect(
      await act('govt_scheme', {'name': 'ABHA'}, 'Open Jan Aushadhi'),
      contains('error'),
    );
    await act('medicine_savings', {
      'medicine': 'Paracetamol 650 mg',
    }, 'Find savings for Paracetamol 650 mg');
    expect(tools.benefitRequest?.id, 'Paracetamol 650 mg');
    expect(
      await act('medicine_savings', {
        'medicine': 'Metformin',
      }, 'Find savings for Paracetamol'),
      contains('error'),
    );
  });

  PersonalDietPlan diet(String title, String member) => PersonalDietPlan(
    title: title,
    memberName: member,
    meals: [
      PlanMeal(name: 'Breakfast', time: '08:00', items: ['Test meal']),
    ],
  );

  test('uses stable diet plan IDs and removes a named plan from family sync only on confirmation', () async {
    final lena = diet('Weekday Meals', 'Lena');
    final hana = diet('Weekend Meals', 'Hana');
    final cloud = FakeCloud();
    await store.attachSync(FakeSyncService(cloud));
    await store.createFamily();
    store.saveDietPlan(lena);
    store.saveDietPlan(hana);
    final code = store.sync.familyCode!;
    expect(
      cloud.families[code]?['diet']?.keys,
      containsAll([lena.id, hana.id]),
    );
    await act('diet_plan', {
      'operation': 'open',
      'plan_id': lena.id,
    }, 'Open Weekday Meals');
    expect(tools.benefitRequest?.id, lena.id);
    expect(
      await act('diet_plan', {
        'operation': 'remove',
        'plan_id': hana.id,
      }, 'Remove Weekday Meals'),
      contains('error'),
    );
    expect(
      await act(
        'diet_plan',
        {'operation': 'remove'},
        'Remove Weekday Meals',
        confirm: (_) async => false,
      ),
      {'status': 'cancelled'},
    );
    expect(store.personalDietPlans, hasLength(2));
    expect(
      await act('diet_plan', {'operation': 'remove'}, 'Remove Weekday Meals'),
      {'status': 'done'},
    );
    expect(store.personalDietPlans.single.id, hana.id);
    expect(cloud.families[code]?['diet']?.keys, [hana.id]);
  });

  testWidgets(
    'Ask Voice opens the actual scheme, filtered savings, named diet and quote comparison',
    (tester) async {
      const tts = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        tts,
        (call) async => call.method == 'getLanguages' ? <String>[] : 1,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(tts, null));
      final plan = diet('Weekend Meals', 'Hana');
      store.medicines.add(
        Medicine(
          name: 'Paracetamol',
          dosage: '650 mg',
          assignedMemberId: store.thisPhoneProfile!.id,
        ),
      );
      store.saveDietPlan(diet('Weekday Meals', 'Lena'));
      store.saveDietPlan(plan);
      final steps = [
        calls([
          ('govt_scheme', {'name': 'AB-PMJAY'}),
        ]),
        answer('Opening the scheme.'),
        calls([
          ('medicine_savings', {'medicine': 'Paracetamol 650 mg'}),
        ]),
        answer('Opening the medicine list.'),
        calls([
          ('diet_plan', {'operation': 'open', 'plan_id': plan.id}),
        ]),
        answer('Opening saved diet plan.'),
        calls([('compare_insurance', quotes)]),
        answer('Opening insurance comparison.'),
      ];
      final client = ApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient((req) async {
          expect(req.url.path, '/ai/agent');
          expect(jsonDecode(req.body)['action_version'], 8);
          return http.Response(jsonEncode(steps.removeAt(0)), 200);
        }),
      );
      tester.view.physicalSize = const Size(390, 2450);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediRoutineApp(
          store: store,
          api: client,
          launch: const LaunchOptions(noSplash: true),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> send(String question) async {
        final trigger = find.byKey(const Key('home-ask-voice'));
        await tester.ensureVisible(trigger);
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), question);
        await tester.pump();
        await tester.tap(find.byKey(const Key('voice-send')));
        await tester.pumpAndSettle();
      }

      Future<void> close() async {
        await tester.tap(find.text('Close').last);
        await tester.pumpAndSettle();
      }

      await send('Open Ayushman card coverage');
      expect(find.text('AB-PMJAY'), findsOneWidget);
      await close();
      await send('Open savings for Paracetamol 650 mg');
      final filter = tester.widget<TextField>(
        find.byKey(const Key('savings-search')),
      );
      expect(filter.controller?.text, 'Paracetamol 650 mg');
      expect(find.text('Paracetamol'), findsOneWidget);
      expect(find.text('Crocin 650 Advance'), findsNothing);
      await close();
      await send('Open Weekend Meals');
      expect(find.text('Weekend Meals'), findsOneWidget);
      expect(find.text('Weekday Meals'), findsNothing);
      await close();
      await send(quoteQuestion);
      expect(
        find.textContaining('Lowest entered annual quote'),
        findsOneWidget,
      );
      expect(find.text('Within your annual budget'), findsOneWidget);
      expect(find.text('Above your annual budget'), findsOneWidget);
      expect(steps, isEmpty);
    },
  );
}
