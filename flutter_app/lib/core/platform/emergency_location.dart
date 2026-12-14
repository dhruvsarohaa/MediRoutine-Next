import 'dart:async';

import 'package:geolocator/geolocator.dart';

enum LocationState { available, disabled, denied, deniedForever, unavailable }

/// Coordinates only; unlike LocationService.swift:13-15 there is no preset patient address.
class EmergencyLocation {
  const EmergencyLocation(this.state, {this.latitude, this.longitude});
  final LocationState state;
  final double? latitude, longitude;
  bool get available => state == LocationState.available;
  String get description => switch (state) {
    LocationState.available => 'Coordinates from this device',
    LocationState.disabled => 'Location services are off',
    LocationState.denied => 'Location permission denied',
    LocationState.deniedForever =>
      'Location permission blocked; enable in settings',
    LocationState.unavailable => 'Location unavailable',
  };
  String get coordinates => available
      ? '${latitude!.abs().toStringAsFixed(4)}° ${latitude! >= 0 ? 'N' : 'S'}, ${longitude!.abs().toStringAsFixed(4)}° ${longitude! >= 0 ? 'E' : 'W'}'
      : 'Location unavailable';
  String? get mapsUrl => available
      ? 'https://maps.apple.com/?ll=$latitude,$longitude&q=Emergency+Patient+Location'
      : null;
}

/// One foreground request with permission checks and a timeout (LocationService.swift).
/// Callback injection keeps permission branches testable without platform prompts.
class EmergencyLocationService {
  EmergencyLocationService({
    Future<bool> Function()? enabled,
    Future<LocationPermission> Function()? check,
    Future<LocationPermission> Function()? request,
    Future<EmergencyLocation> Function()? locate,
  }) : _enabled = enabled ?? Geolocator.isLocationServiceEnabled,
       _check = check ?? Geolocator.checkPermission,
       _request = request ?? Geolocator.requestPermission,
       _locate = locate ?? _position;
  final Future<bool> Function() _enabled;
  final Future<LocationPermission> Function() _check, _request;
  final Future<EmergencyLocation> Function() _locate;
  static Future<EmergencyLocation> _position() async {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );
    return EmergencyLocation(
      LocationState.available,
      latitude: p.latitude,
      longitude: p.longitude,
    );
  }

  Future<EmergencyLocation> load() async {
    try {
      if (!await _enabled()) {
        return const EmergencyLocation(LocationState.disabled);
      }
      var permission = await _check();
      if (permission == LocationPermission.denied) {
        permission = await _request();
      }
      if (permission == LocationPermission.deniedForever) {
        return const EmergencyLocation(LocationState.deniedForever);
      }
      if (permission == LocationPermission.unableToDetermine) {
        return const EmergencyLocation(LocationState.unavailable);
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return const EmergencyLocation(LocationState.denied);
      }
      final result = await _locate().timeout(const Duration(seconds: 15));
      if (result.available &&
          (result.latitude == null ||
              result.longitude == null ||
              !result.latitude!.isFinite ||
              !result.longitude!.isFinite ||
              result.latitude!.abs() > 90 ||
              result.longitude!.abs() > 180)) {
        return const EmergencyLocation(LocationState.unavailable);
      }
      return result;
    } catch (_) {
      return const EmergencyLocation(LocationState.unavailable);
    }
  }
}
