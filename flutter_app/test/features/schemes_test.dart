import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mediroutine/features/schemes/schemes_sheet.dart';
import 'package:mediroutine/store/app_store.dart';

void main() {
  late AppStore store;
  final opened = <Uri>[];
  Future<void> setup(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance())..load();
    opened.clear();
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: MaterialApp(
          home: Scaffold(
            body: GovtSchemesSheet(
              launcher: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('category filters and name/acronym/summary search compose', (
    t,
  ) async {
    await setup(t);
    expect(store.govtSchemes, hasLength(6));
    await t.tap(find.byKey(const Key('scheme-category-Generic Meds')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('scheme-PMBJP')), findsOneWidget);
    expect(find.byKey(const Key('scheme-hero')), findsNothing);
    await t.enterText(find.byKey(const Key('scheme-search')), 'no match');
    await t.pumpAndSettle();
    expect(find.text('No schemes match this search.'), findsOneWidget);
    await t.tap(find.byKey(const Key('scheme-category-All')));
    await t.enterText(find.byKey(const Key('scheme-search')), 'abha');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('scheme-ABHA')), findsOneWidget);
    expect(find.byKey(const Key('scheme-hero')), findsNothing);
    await t.enterText(
      find.byKey(const Key('scheme-search')),
      'paperless sharing',
    );
    await t.pumpAndSettle();
    expect(find.byKey(const Key('scheme-ABHA')), findsOneWidget);
  });
  testWidgets('Vay Vandana explains the 70+ cover and links to NHA', (t) async {
    await setup(t);
    await t.tap(find.byKey(const Key('scheme-Vay Vandana')));
    await t.pumpAndSettle();
    expect(find.textContaining('additional shared cover'), findsOneWidget);
    for (final item in [
      ('scheme-eligibility-portal', 'https://beneficiary.nha.gov.in/'),
      ('scheme-find-hospitals', 'https://hem.nha.gov.in/search'),
      ('scheme-call-helpline', 'tel:14555'),
    ]) {
      await t.tap(find.byKey(ValueKey(item.$1)));
      await t.pumpAndSettle();
      expect(opened.last, Uri.parse(item.$2));
    }
  });
}
