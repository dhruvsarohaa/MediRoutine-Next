import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/schemes/family_schemes_sheet.dart';
import 'package:mediroutine/features/schemes/nearby_camps_sheet.dart';
import 'package:mediroutine/features/schemes/schemes_sheet.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  void size(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets(
    'scheme matches and saved states use profile IDs and open official sources',
    (tester) async {
      size(tester);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final store = AppStore(preferences)..load();
      final elder = store.addFamilyMember(
        name: 'Same name',
        relation: 'Grandparent',
        age: 70,
        condition: '',
        phone: '',
      );
      final adult = store.addFamilyMember(
        name: 'Same name',
        relation: 'Sibling',
        age: 69,
        condition: '',
        phone: '',
      );
      final child = store.addFamilyMember(
        name: 'Same name',
        relation: 'Child',
        age: 17,
        condition: '',
        phone: '',
      );
      final unknown = store.addFamilyMember(
        name: 'Same name',
        relation: 'Family',
        age: 0,
        condition: '',
        phone: '',
      );
      final opened = <Uri>[];
      Future<void> openSchemes(AppStore source) async {
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: source,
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
        await tester.tap(find.byKey(const Key('family-schemes')));
        await tester.pumpAndSettle();
      }

      await openSchemes(store);

      Future<void> select(String id) async {
        final picker = find.byKey(const Key('scheme-family-member'));
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(FamilySchemesSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scrollable.position.jumpTo(scrollable.position.minScrollExtent);
        await tester.pumpAndSettle();
        await tester.tap(picker);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('scheme-family-member-$id')));
        await tester.pumpAndSettle();
      }

      Future<void> selectState(String state) async {
        final menu = find.byKey(const Key('scheme-state'));
        final dropdown = tester.widget<DropdownButton<String>>(menu);
        dropdown.onChanged!(
          dropdown.items!.singleWhere((option) => option.value == state).value,
        );
        await tester.pumpAndSettle();
      }

      await select(elder.id);
      final oldAgeScheme = find.byKey(const Key('family-scheme-Vay Vandana'));
      final esiScheme = find.byKey(const Key('family-scheme-ESI'));
      expect(oldAgeScheme, findsOneWidget);
      await tester.tap(find.byKey(const Key('scheme-esi')));
      await tester.pumpAndSettle();
      expect(esiScheme, findsOneWidget);
      await tester.tap(find.byKey(const Key('scheme-state')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('scheme-state-Maharashtra')).last);
      await tester.pumpAndSettle();
      final stateScheme = find.text('Mahatma Jyotirao Phule Jan Arogya Yojana');
      expect(stateScheme, findsOneWidget);

      await select(adult.id);
      expect(oldAgeScheme, findsNothing);
      expect(esiScheme, findsNothing);
      expect(stateScheme, findsNothing);
      await selectState('Uttar Pradesh');
      final upScheme = find.text('Mukhyamantri Jan Arogya Abhiyan');
      expect(upScheme, findsOneWidget);
      await tester.ensureVisible(upScheme);
      await tester.tap(upScheme);
      await tester.pumpAndSettle();
      expect(opened.removeLast(), Uri.parse('https://sachis.in/about-mmjaa'));

      await select(child.id);
      final screening = find.text('Rashtriya Bal Swasthya Karyakram 2.0');
      final keralaChild = find.text('Arogya Kiranam');
      expect(upScheme, findsNothing);
      expect(screening, findsOneWidget);
      expect(keralaChild, findsNothing);
      await tester.ensureVisible(screening);
      await tester.tap(screening);
      await tester.pumpAndSettle();
      expect(
        opened.removeLast(),
        Uri.parse(
          'https://www.pib.gov.in/PressReleasePage.aspx?PRID=2257617&lang=2&reg=48',
        ),
      );
      await selectState('Kerala');
      expect(keralaChild, findsOneWidget);
      await tester.ensureVisible(keralaChild);
      await tester.tap(keralaChild);
      await tester.pumpAndSettle();
      expect(
        opened.removeLast(),
        Uri.parse('https://gmctcr.kerala.gov.in/content?cid=32'),
      );

      await select(adult.id);
      expect(upScheme, findsOneWidget);
      expect(keralaChild, findsNothing);
      expect(screening, findsNothing);
      await selectState('Gujarat');
      final maternity = find.text('Mukhyamantri Matrushakti Yojana');
      const nationalMaternity = {
        'Janani Shishu Suraksha Karyakram':
            'https://nhm.gov.in/index4.php?lang=1&level=0&lid=171&linkid=150',
        'Pradhan Mantri Surakshit Matritva Abhiyan':
            'https://pmsma.mohfw.gov.in/',
        'Pradhan Mantri Matru Vandana Yojana': 'https://spniwcd.wcd.gov.in/pradhan-mantri-matru-vandana-yojna/faqs',
      };
      expect(maternity, findsNothing);
      for (final name in nationalMaternity.keys) {
        expect(find.text(name), findsNothing);
      }
      final preference = find.byKey(const Key('scheme-maternity'));
      await tester.ensureVisible(preference);
      await tester.tap(preference);
      await tester.pumpAndSettle();
      expect(maternity, findsOneWidget);
      for (final MapEntry(key: name, value: url) in nationalMaternity.entries) {
        final scheme = find.text(name);
        await tester.ensureVisible(scheme);
        await tester.tap(scheme);
        await tester.pumpAndSettle();
        expect(opened.removeLast(), Uri.parse(url));
      }

      await select(unknown.id);
      expect(screening, findsNothing);
      expect(maternity, findsNothing);
      for (final name in nationalMaternity.keys) {
        expect(find.text(name), findsNothing);
      }

      final official = find.byKey(const Key('current-myscheme-search'));
      await tester.ensureVisible(official);
      await tester.tap(official);
      await tester.pumpAndSettle();
      expect(
        opened.single,
        Uri.parse('https://search.myscheme.gov.in/search/user-journey'),
      );
      expect(opened.single.query, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      final reopenedStore = AppStore(preferences)..load();
      await openSchemes(reopenedStore);
      await select(elder.id);
      expect(stateScheme, findsOneWidget);
      expect(esiScheme, findsNothing);
      await select(adult.id);
      expect(maternity, findsNothing);
      final stateMenu = find.byKey(const Key('scheme-state'));
      expect(tester.widget<DropdownButton<String>>(stateMenu).value, 'Gujarat');
      await selectState('Odisha');
      final odisha = find.text('Gopabandhu Jana Arogya Yojana');
      await tester.ensureVisible(odisha);
      await tester.tap(odisha);
      await tester.pumpAndSettle();
      expect(opened.last, Uri.parse('https://gjay.odisha.gov.in/'));
      await selectState('');
      expect(odisha, findsNothing);
      expect(reopenedStore.schemeRegionFor(adult.id), isNull);
      await select(child.id);
      expect(keralaChild, findsOneWidget);
    },
  );

  testWidgets(
    'PIN search labels district results and shows tests, registration and the notice',
    (tester) async {
      size(tester);
      final calls = <Map<String, dynamic>>[];
      final opened = <Uri>[];
      const source =
          'https://mybharat.gov.in/pages/health_and_fitness_detail?event_name=Ward-camp&key=1001234100';
      final api = ApiClient(
        baseUrl: 'https://fixture.example',
        client: MockClient((request) async {
          expect(request.url.path, '/health-camps/nearby');
          calls.add((jsonDecode(request.body) as Map).cast<String, dynamic>());
          return http.Response(
            jsonEncode({
              'pinCode': '560001',
              'district': 'Bengaluru Urban',
              'checkedAt': '2026-12-07T11:30:00+05:30',
              'camps': [
                {
                  'title': 'Ward health camp',
                  'startsOn': '2026-12-20',
                  'venue': 'Ward hall',
                  'pinCode': '560002',
                  'organizer': 'District health office',
                  'freeTests': ['Blood pressure check'],
                  'registration': 'on_site',
                  'sourceUrl': source,
                },
              ],
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        Provider.value(
          value: api,
          child: MaterialApp(
            home: Scaffold(
              body: NearbyCampsSheet(
                launcher: (uri) async {
                  opened.add(uri);
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      final search = find.byKey(const Key('camp-search'));
      final semantics = tester.ensureSemantics();
      try {
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        expect(
          find.bySemanticsLabel('Enter a valid six-digit Indian PIN code.'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
      await tester.enterText(find.byKey(const Key('camp-pin')), '560001');
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(calls.single, {'pin_code': '560001'});
      expect(find.text('District Bengaluru Urban'), findsOneWidget);
      expect(find.text('PIN code 560002'), findsOneWidget);
      expect(find.text('Ward health camp'), findsOneWidget);
      expect(find.text('Blood pressure check'), findsOneWidget);
      expect(find.text('Register at the venue.'), findsOneWidget);
      await tester.tap(find.text('Official camp notice'));
      await tester.pumpAndSettle();
      expect(opened.single.toString(), source);
    },
  );

  testWidgets('camp notices open the verified organizer URL only', (
    tester,
  ) async {
    size(tester);
    const source = 'https://www.novarace.in/events/lions-test-screening/';
    final opened = <Uri>[];
    const camp = {
      'title': 'Community vision event',
      'startsOn': '2026-12-20',
      'venue': 'Local stadium',
      'pinCode': '560102',
      'organizer': 'Lions International',
      'freeTests': ['Eye screening'],
      'audience': 'Open to local residents',
      'registration': 'notice',
    };
    final api = ApiClient(
      baseUrl: 'https://fixture.example',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'pinCode': '560102',
            'checkedAt': '2026-12-07T11:30:00+05:30',
            'usedMaps': true,
            'camps': [
              {...camp, 'sourceUrl': source},
              {
                ...camp,
                'title': 'Outside source',
                'sourceUrl': 'https://www.novarace.in.example/events/lions-test-screening/',
              },
            ],
          }),
          200,
        ),
      ),
    );
    await tester.pumpWidget(
      Provider.value(
        value: api,
        child: MaterialApp(
          home: Scaffold(
            body: NearbyCampsSheet(
              launcher: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('camp-pin')), '560102');
    await tester.tap(find.byKey(const Key('camp-search')));
    await tester.pumpAndSettle();
    expect(find.text('Location from Google Maps'), findsOneWidget);
    expect(find.text('Eye screening'), findsOneWidget);
    expect(find.text('Outside source'), findsNothing);
    await tester.tap(find.text('Official camp notice'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), source);
  });
}
