import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mediroutine/core/platform/emergency_location.dart';
import 'package:mediroutine/features/emergency/sos_state.dart';

void main() {
  test('countdown fires on fifth tick exactly once', () {
    final c = SosCountdown();
    expect(c.tick(), isFalse);
    c.start();
    expect(c.remaining, 5);
    for (var i = 4; i >= 1; i--) {
      expect(c.tick(), isFalse);
      expect(c.remaining, i);
    }
    expect(c.tick(), isTrue);
    expect(c.phase, SosPhase.ready);
    expect(c.tick(), isFalse);
    expect(c.finishNow(), isFalse);
    expect(c.remaining, 0);
  });
  test('cancel prevents completion, restart resets, open now is once only', () {
    final c = SosCountdown()..start();
    for (var i = 0; i < 4; i++) {
      c.tick();
    }
    c.cancel();
    expect(c.phase, SosPhase.cancelled);
    expect(c.tick(), isFalse);
    c.start();
    expect(c.remaining, 5);
    c.tick();
    c.start();
    expect(c.remaining, 5);
    expect(c.finishNow(), isTrue);
    expect(c.finishNow(), isFalse);
    c.cancel();
    expect(c.phase, SosPhase.ready);
  });
  test('SMS text matches Swift fields; URI preserves special characters and newlines', () {
    final text = emergencySmsBody(
      name: 'A & B + परिवार',
      bloodGroup: 'O+',
      location: 'Location unavailable',
    );
    expect(
      text,
      'EMERGENCY SOS: I need medical assistance!\nPatient: A & B + परिवार (Blood O+)\nLocation: Location unavailable\nMaps: Unavailable',
    );
    final uri = emergencySmsUri(text);
    expect(uri.scheme, 'sms');
    expect(uri.queryParameters['body'], text);
    expect(text.contains('28.6139'), isFalse);
  });
  test('coordinates preserve hemispheres and map exists only for an actual position', () {
    const l = EmergencyLocation(
      LocationState.available,
      latitude: -12.34,
      longitude: -76.5,
    );
    expect(l.coordinates, '12.3400° S, 76.5000° W');
    expect(l.mapsUrl, contains('ll=-12.34,-76.5'));
    const missing = EmergencyLocation(LocationState.unavailable);
    expect(missing.mapsUrl, isNull);
  });
  for (final state in [
    LocationPermission.denied,
    LocationPermission.deniedForever,
    LocationPermission.unableToDetermine,
  ]) {
    test(
      'permission $state has no location and does not query a position',
      () async {
        var requested = 0;
        var located = 0;
        final service = EmergencyLocationService(
          enabled: () async => true,
          check: () async => state,
          request: () async {
            requested++;
            return state;
          },
          locate: () async {
            located++;
            return const EmergencyLocation(
              LocationState.available,
              latitude: 1,
              longitude: 2,
            );
          },
        );
        final result = await service.load();
        expect(result.available, isFalse);
        expect(
          result.state,
          state == LocationPermission.deniedForever
              ? LocationState.deniedForever
              : state == LocationPermission.unableToDetermine
              ? LocationState.unavailable
              : LocationState.denied,
        );
        expect(result.mapsUrl, isNull);
        expect(located, 0);
        expect(requested, state == LocationPermission.denied ? 1 : 0);
      },
    );
  }
  test('disabled service stops before permission request', () async {
    final s = EmergencyLocationService(
      enabled: () async => false,
      check: () async => throw StateError('must not check'),
    );
    expect((await s.load()).state, LocationState.disabled);
  });
  test('permission can be granted after request', () async {
    final s = EmergencyLocationService(
      enabled: () async => true,
      check: () async => LocationPermission.denied,
      request: () async => LocationPermission.whileInUse,
      locate: () async => const EmergencyLocation(
        LocationState.available,
        latitude: 10,
        longitude: 20,
      ),
    );
    expect((await s.load()).coordinates, '10.0000° N, 20.0000° E');
  });
  test(
    'position timeout, platform errors and invalid coordinates are unavailable',
    () async {
      for (final loader in <Future<EmergencyLocation> Function()>[
        () async => throw TimeoutException('timeout'),
        () async => throw StateError('unsupported'),
        () async => const EmergencyLocation(
          LocationState.available,
          latitude: 200,
          longitude: 0,
        ),
      ]) {
        final s = EmergencyLocationService(
          enabled: () async => true,
          check: () async => LocationPermission.always,
          locate: loader,
        );
        expect((await s.load()).state, LocationState.unavailable);
      }
    },
  );
}
