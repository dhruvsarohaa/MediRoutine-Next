import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/platform/emergency_location.dart';
import 'package:mediroutine/features/savings/nearby_pharmacy_sheet.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'nearby search sends the location only after the user taps and shows sourced results',
    (tester) async {
      final requests = <Map<String, dynamic>>[];
      final api = ApiClient(
        baseUrl: 'https://fixture.example',
        client: MockClient((request) async {
          expect(request.url.path, '/pharmacies/nearby');
          expect(request.url.queryParameters['include_mapped_kendras'], 'true');
          requests.add(
            (jsonDecode(request.body) as Map).cast<String, dynamic>(),
          );
          return http.Response(
            jsonEncode({
              'kind': 'pharmacy',
              'radiusKm': 5,
              'listings': [
                {
                  'placeId': 'FixtureStoreId',
                  'name': 'Fixture Pharmacy',
                  'address': 'Fixture address',
                  'distanceKm': 2.5,
                  'rating': 4.7,
                  'ratingCount': 42,
                  'phone': '+911205550100',
                },
              ],
            }),
            200,
          );
        }),
      );
      tester.view.physicalSize = const Size(390, 870);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Provider.value(
          value: api,
          child: MaterialApp(
            home: Scaffold(
              body: NearbyPharmacySheet(
                locate: () async => const EmergencyLocation(
                  LocationState.available,
                  latitude: 28.612345,
                  longitude: 77.234567,
                ),
              ),
            ),
          ),
        ),
      );
      expect(requests, isEmpty);
      await tester.tap(find.byKey(const Key('medicine-access-location')));
      await tester.pumpAndSettle();
      expect(requests.single, {'latitude': 28.6123, 'longitude': 77.2346});
      expect(find.text('Fixture Pharmacy'), findsOneWidget);
      expect(find.text('Google Maps'), findsOneWidget);
      expect(
        find.text(
          'Call the pharmacy to confirm availability, prices and discounts.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('a mapped Kendra shows its snapshot and opens its original map', (
    tester,
  ) async {
    final opened = <Uri>[];
    final api = ApiClient(
      baseUrl: 'https://fixture.example',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'kind': 'kendra',
            'source': 'openstreetmap',
            'sourceDate': '2026-10-09',
            'listings': [
              {
                'placeId': 'osm_123456',
                'name': 'Mapped Jan Aushadhi Kendra',
                'address': 'Fixture address',
                'distanceKm': 0.4,
                'rating': null,
                'ratingCount': 0,
                'phone': null,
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
            body: NearbyPharmacySheet(
              locate: () async => const EmergencyLocation(
                LocationState.available,
                latitude: 28.61,
                longitude: 77.23,
              ),
              launcher: (uri) async {
                opened.add(uri);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('medicine-access-location')));
    await tester.pumpAndSettle();

    expect(find.text('Mapped Jan Aushadhi Kendra'), findsOneWidget);
    expect(find.text('Google Maps'), findsNothing);
    expect(find.text('Call pharmacy'), findsNothing);
    await tester.tap(find.text('© OpenStreetMap contributors · 2026-10-09'));
    await tester.tap(find.text('Open in Maps'));
    expect(opened, [
      Uri.parse('https://www.openstreetmap.org/copyright'),
      Uri.parse('https://www.openstreetmap.org/node/123456'),
    ]);
  });

  testWidgets(
    'stock uses only the selected medicines after tapping a configured store',
    (tester) async {
      final sent = <Map<String, dynamic>>[];
      final changes = ValueNotifier<bool>(true);
      addTearDown(changes.dispose);
      final api = ApiClient(
        baseUrl: 'https://fixture.example',
        client: MockClient((request) async {
          if (request.url.path == '/pharmacies/nearby') {
            return http.Response(
              jsonEncode({
                'kind': 'pharmacy',
                'listings': [
                  {
                    'placeId': 'FixtureStoreId',
                    'name': 'Fixture Pharmacy',
                    'address': '',
                    'distanceKm': 2,
                    'ratingCount': 0,
                    'stockCheck': 'staging',
                  },
                ],
              }),
              200,
            );
          }
          expect(request.url.path, '/pharmacies/stock');
          sent.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'source': 'eVitalRx',
              'environment': 'staging',
              'items': [
                {
                  'packs': [
                    {
                      'description': '10 tablets',
                      'product': 'Example 10 Tablet',
                      'inStock': true,
                      'priceInr': 24,
                      'mrpInr': 30,
                      'discountPercent': 20,
                    },
                    {'description': '15 tablets', 'inStock': false},
                  ],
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
              body: NearbyPharmacySheet(
                locate: () async => const EmergencyLocation(
                  LocationState.available,
                  latitude: 28.61,
                  longitude: 77.23,
                ),
                stockItems: const [(label: 'Example 10', form: 'tablet')],
                selectionIsCurrent: () => changes.value,
                selectionChanges: changes,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('medicine-access-location')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      await tester.tap(find.text('Check test stock and prices'));
      await tester.pumpAndSettle();
      expect(sent.single, {
        'placeId': 'FixtureStoreId',
        'items': [
          {'label': 'Example 10', 'form': 'tablet'},
        ],
      });
      expect(find.text('eVitalRx test data'), findsOneWidget);
      expect(find.text('Example 10 Tablet'), findsOneWidget);
      expect(find.text('In stock'), findsOneWidget);
      expect(find.text('Out of stock'), findsOneWidget);
      expect(find.text('₹24.00'), findsOneWidget);
      expect(find.text('Discount 20%'), findsOneWidget);
      changes.value = false;
      await tester.pumpAndSettle();
      expect(find.text('₹24.00'), findsNothing);
      expect(
        find.text('Medicine selection changed. Reopen this screen.'),
        findsOneWidget,
      );
    },
  );
}
