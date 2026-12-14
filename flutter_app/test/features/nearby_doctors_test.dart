import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/platform/emergency_location.dart';
import 'package:mediroutine/features/doctors/doctor_directory_api.dart';
import 'package:mediroutine/features/doctors/nearby_doctors.dart';
import 'package:provider/provider.dart';

void main() {
  const listing = {
    'placeId': 'SyntheticDoctorId',
    'name': 'Dr. Synthetic Kapoor',
    'address': '123 Fixture Street, New Delhi',
    'mapsUrl': 'https://www.google.com/maps/place/fixture',
    'rating': 4.5,
    'ratingCount': 18,
    'distanceKm': 2.3,
  };
  const contact = {
    ...listing,
    'phone': '+91 120 555 0100',
    'website': 'https://example.com/',
    'registrationFee': {
      'amount': 'INR 200',
      'source': 'Test Clinic',
      'url': 'https://example.com/fees',
    },
    'reviews': [
      {
        'text': 'Example Maps review',
        'author': 'Synthetic reviewer',
        'rating': 4,
      },
    ],
    'otherReviews': [
      {
        'source': 'Test directory',
        'count': 4,
        'rating': 4.2,
        'url': 'https://example.com/reviews',
      },
    ],
  };
  const match = {
    'status': 'matched',
    'name': 'Synthetic Kapoor',
    'registrationNumber': 'REG-4321',
    'council': 'Example State Medical Council',
    'qualification': 'M.B.B.S.',
  };

  late List<http.Request> seen;
  late ApiClient api;

  Future<void> show(
    WidgetTester tester,
    EmergencyLocation location, {
    DoctorSearchRequest? initialSearch,
  }) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    seen = [];
    api = ApiClient(
      baseUrl: 'https://directory.test',
      authToken: () async => 'fixture',
      client: MockClient((request) async {
        expect(request.url.host, 'directory.test');
        expect(request.headers['Authorization'], 'Bearer fixture');
        seen.add(request);
        return http.Response(
          jsonEncode(switch (request.url.path) {
            '/doctors/search' => {
              'doctors': [listing],
            },
            '/doctors/profile' => contact,
            '/doctors/registration' => match,
            _ => throw StateError(request.url.path),
          }),
          200,
        );
      }),
    )..baseUrl = 'https://untrusted-family-config.test';
    addTearDown(api.close);
    await tester.pumpWidget(
      Provider<ApiClient>.value(
        value: api,
        child: MaterialApp(
          home: Scaffold(
            body: NearbyDoctors(
              locate: () async => location,
              initialSearch: initialSearch,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('an initial cardiology search runs without tapping Search', (
    tester,
  ) async {
    await show(
      tester,
      const EmergencyLocation(
        LocationState.available,
        latitude: 28.612345,
        longitude: 77.227589,
      ),
      initialSearch: (specialty: 'Cardiology', area: '', name: ''),
    );
    await tester.pumpAndSettle();
    expect(
      jsonDecode(seen.single.body),
      containsPair('specialty', 'Cardiology'),
    );
    expect(jsonDecode(seen.single.body), containsPair('latitude', 28.61));
    expect(
      find.byKey(const Key('nearby-doctor-SyntheticDoctorId')),
      findsOneWidget,
    );
  });

  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'location is requested by tap and precision is reduced before search',
    (tester) async {
      await show(
        tester,
        const EmergencyLocation(
          LocationState.available,
          latitude: 28.612345,
          longitude: 77.227589,
        ),
      );
      expect(seen, isEmpty);
      await tap(tester, 'doctors-use-location');
      final payload = jsonDecode(seen.single.body);
      expect(payload['latitude'], 28.61);
      expect(payload['longitude'], 77.23);
      await tap(tester, 'nearby-doctor-SyntheticDoctorId');
      expect(find.text('123 Fixture Street, New Delhi'), findsWidgets);
      expect(find.text('+91 120 555 0100'), findsOneWidget);
      expect(find.text('Clinic website'), findsOneWidget);
      expect(find.text('INR 200'), findsOneWidget);
      expect(find.text('Example Maps review'), findsOneWidget);
      expect(find.textContaining('Test directory'), findsOneWidget);
    },
  );

  testWidgets('permission denial supports area search and registry lookup', (
    tester,
  ) async {
    await show(tester, const EmergencyLocation(LocationState.denied));
    await tap(tester, 'doctors-use-location');
    expect(find.textContaining('Location permission denied'), findsOneWidget);
    expect(seen, isEmpty);
    await tester.enterText(find.byKey(const Key('doctors-area')), '110001');
    await tap(tester, 'specialty-Cardiology');
    await tap(tester, 'doctors-submit');
    expect(jsonDecode(seen.single.body), containsPair('area', '110001'));
    expect(
      jsonDecode(seen.single.body),
      containsPair('specialty', 'Cardiology'),
    );
    expect(jsonDecode(seen.single.body), isNot(contains('latitude')));
    await tap(tester, 'verify-known-doctor');
    await tester.enterText(
      find.byKey(const Key('doctor-reg-name')),
      'Dr. Synthetic Kapoor',
    );
    await tester.enterText(
      find.byKey(const Key('doctor-reg-number')),
      'REG-4321',
    );
    await tester.enterText(
      find.byKey(const Key('doctor-reg-council')),
      'Example State Medical Council',
    );
    await tap(tester, 'doctor-reg-submit');
    expect(find.byKey(const Key('doctor-registry-match')), findsOneWidget);
    expect(find.textContaining('M.B.B.S.'), findsOneWidget);
  });
}
