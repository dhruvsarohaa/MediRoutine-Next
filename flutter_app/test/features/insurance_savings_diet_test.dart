import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mediroutine/features/insurance/insurance_sheet.dart';
import 'package:mediroutine/features/insurance/insurance_comparison_sheet.dart';
import 'package:mediroutine/features/savings/savings_sheet.dart';
import 'package:mediroutine/features/diet/diet_sheet.dart';
import 'package:mediroutine/models/diet_plan.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:mediroutine/store/seed_insurance.dart';

void main() {
  late AppStore store;
  Future<void> setup(WidgetTester t, Widget screen, {bool dark = false}) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 11, 2),
    )..load(includeDemoData: true);
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: MaterialApp(
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(body: screen),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'policy form validates required fields then adds and displays reference e-card',
    (t) async {
      await setup(t, const InsuranceVaultSheet());
      await t.tap(find.text('Add Policy'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save Policy'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Enter insurer, policy number'),
        findsOneWidget,
      );
      for (final pair in [
        ('insurer', 'Demo Insurer'),
        ('number', 'DEMO-123'),
        ('holder', 'Demo Person'),
      ]) {
        await t.enterText(find.byKey(Key('policy-${pair.$1}')), pair.$2);
      }
      await t.tap(find.text('Save Policy'));
      await t.pumpAndSettle();
      expect(store.insurancePolicies.first.policyNumber, 'DEMO-123');
      expect(find.text('DEMO-123'), findsOneWidget);
      expect(store.insurancePolicies.first.cashlessHelpline, isEmpty);
      expect(store.insurancePolicies.first.validTill, isNull);
      await t.tap(find.text('View saved policy'));
      await t.pumpAndSettle();
      expect(find.text('Policy Reference'), findsOneWidget);
      expect(find.byType(DropdownButton<String>), findsNothing);
    },
  );
  testWidgets('carousel selection and delete keep current details valid', (
    t,
  ) async {
    await setup(t, const InsuranceVaultSheet());
    for (final policy in seedInsurancePolicies(store.now).take(2)) {
      store.addInsurancePolicy(policy);
    }
    await t.pumpAndSettle();
    final old = store.insurancePolicies[1];
    await t.drag(find.byType(PageView), const Offset(-380, 0));
    await t.pumpAndSettle();
    expect(find.text(old.tpaName), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Delete Policy from Vault'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Delete Policy from Vault'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(store.insurancePolicies.any((p) => p.id == old.id), isFalse);
  });
  testWidgets('empty vault has an add action and no invalid detail access', (
    t,
  ) async {
    await setup(t, const InsuranceVaultSheet());
    for (final p in [...store.insurancePolicies]) {
      store.deleteInsurancePolicy(p.id);
    }
    await t.pumpAndSettle();
    expect(find.text('No Health Insurance Added Yet'), findsOneWidget);
    expect(find.text('Add First Policy'), findsOneWidget);
  });

  testWidgets('add policy uses app-styled fields and popup theme selection', (
    t,
  ) async {
    await setup(t, const AddPolicySheet());
    for (final field in t.widgetList<TextField>(find.byType(TextField))) {
      expect(field.decoration!.border, InputBorder.none);
      expect(field.decoration!.enabledBorder, InputBorder.none);
      expect(field.decoration!.labelText, isNull);
    }
    expect(find.byType(DropdownButton<String>), findsNothing);
    await t.scrollUntilVisible(
      find.text('Card Color Theme'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Sky Blue'));
    await t.pumpAndSettle();
    await t.tap(find.text('Emerald').last);
    await t.pumpAndSettle();
    expect(find.text('Emerald'), findsOneWidget);
  });

  testWidgets('TPA action hands the source number to the dialer launcher', (
    t,
  ) async {
    final opened = <Uri>[];
    await setup(
      t,
      InsuranceVaultSheet(
        launcher: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    store.addInsurancePolicy(seedInsurancePolicies(store.now).first);
    await t.pumpAndSettle();
    await t.tap(find.text('TPA call'));
    await t.pumpAndSettle();
    expect(opened.single.scheme, 'tel');
    expect(
      opened.single.path,
      store.insurancePolicies.first.cashlessHelpline.replaceAll(' ', ''),
    );
  });
  testWidgets('insurance compares age, entered quotes and family size', (
    t,
  ) async {
    final opened = <Uri>[];
    await setup(
      t,
      InsuranceComparisonSheet(
        launcher: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    await t.enterText(find.byKey(const ValueKey('insurance-age')), '68');
    await t.enterText(find.byKey(const ValueKey('insurance-budget')), '24000');
    await t.pumpAndSettle();
    expect(find.textContaining('₹22,347'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('quote-Senior Citizens Red Carpet')));
    await t.pumpAndSettle();
    expect(opened.single.host, 'www.starhealth.in');
    await t.enterText(
      find.widgetWithText(TextFormField, 'Annual quote you received (₹)').first,
      '23000',
    );
    await t.pumpAndSettle();
    expect(find.text('Within your annual budget'), findsOneWidget);
    await t.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('Care Supreme Senior')),
        matching: find.byType(TextFormField),
      ),
      '26000',
    );
    await t.pumpAndSettle();
    expect(find.text('Above your annual budget'), findsOneWidget);
    expect(
      find.textContaining('Senior Citizens Red Carpet · ₹23,000'),
      findsOneWidget,
    );
    await t.tap(find.text('Family floater'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('insurance-adults')), '4');
    await t.pumpAndSettle();
    expect(find.text('my: Optima Secure'), findsOneWidget);
    expect(find.text('Care Supreme'), findsNothing);
    expect(find.text('Senior Citizens Red Carpet'), findsNothing);
    expect(find.text('Within your annual budget'), findsNothing);
    expect(
      find.text('Verified policyholder reviews are unavailable.'),
      findsOneWidget,
    );
  });
  testWidgets(
    'savings shows a selected family member’s actual medicines and prepares a delivery list',
    (t) async {
      final opened = <Uri>[];
      await setup(
        t,
        MedicineSavingsSheet(
          launcher: (uri) async {
            opened.add(uri);
            return true;
          },
        ),
      );
      expect(
        find.text('No saved medicines for this family member.'),
        findsOneWidget,
      );
      final self = store.thisPhoneProfile!;
      final relative = store.addFamilyMember(
        name: self.name,
        relation: 'Sister',
        age: 35,
        condition: '',
        phone: '5551232020',
      );
      final first = Medicine(
        name: 'My saved medicine',
        dosage: '10 mg',
        assignedMemberId: self.id,
      );
      final second = Medicine(
        name: 'Relative saved medicine',
        dosage: '20 mg',
        assignedMemberId: relative.id,
      );
      store.medicines.addAll([first, second]);
      await t.enterText(find.byKey(const Key('savings-search')), 'saved');
      await t.pumpAndSettle();
      expect(find.text(first.name), findsOneWidget);
      expect(find.text(second.name), findsNothing);
      await t.tap(find.byKey(Key('medicine-access-select-${first.id}')));
      await t.tap(find.byKey(const Key('medicine-access-member')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('medicine-access-member-${relative.id}')));
      await t.pumpAndSettle();
      expect(find.text(second.name), findsOneWidget);
      expect(find.text(first.name), findsNothing);
      await t.tap(find.byKey(Key('medicine-access-select-${second.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('medicine-access-delivery')));
      await t.pumpAndSettle();
      expect(find.text('Delivery medicine list'), findsOneWidget);
      expect(find.text('Relative saved medicine 20 mg'), findsOneWidget);
      expect(find.text('My saved medicine 10 mg'), findsNothing);
      expect(opened, isEmpty);
      await t.tap(find.byKey(Key('medicine-online-tata-${second.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('medicine-online-apollo-${second.id}')));
      await t.pumpAndSettle();
      expect(opened, [
        Uri.https('www.1mg.com', '/search/all', {
          'name': 'Relative saved medicine 20 mg tablet',
        }),
        Uri(
          scheme: 'https',
          host: 'www.apollopharmacy.in',
          pathSegments: [
            'search-medicines',
            'Relative saved medicine 20 mg tablet',
          ],
        ),
      ]);
      expect(second.stockCount, 30);
    },
  );
  testWidgets(
    'sample diet selector changes source notes without writing water or vitals',
    (t) async {
      await setup(
        t,
        const DietPlanSheet(initialPlanId: PersonalDietPlan.sampleId),
      );
      final before = store.vitals.map((v) => v.toJson()).toList();
      await t.tap(find.byKey(const Key('diet-condition-1')));
      await t.pumpAndSettle();
      expect(
        find.text('Low-Sodium BP source notes (medical review)'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('diet-log-water')), findsNothing);
      expect(store.waterLoggedTodayMl, 0);
      expect(store.vitals.map((v) => v.toJson()).toList(), before);
    },
  );
  testWidgets('dark diet uses source labels without stock fields or tiles', (
    t,
  ) async {
    await setup(
      t,
      const DietPlanSheet(initialPlanId: PersonalDietPlan.sampleId),
      dark: true,
    );
    expect(find.textContaining('Source nutrition examples'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    expect(t.takeException(), isNull);
  });
}
