/// Cancelable five-second countdown (EmergencyHelpView.swift:420-461).
/// A completed countdown cannot fire twice; a new start resets it.
enum SosPhase { idle, counting, cancelled, ready }

class SosCountdown {
  SosPhase phase = SosPhase.idle;
  int remaining = 5;
  void start() {
    remaining = 5;
    phase = SosPhase.counting;
  }

  void cancel() {
    if (phase == SosPhase.counting) phase = SosPhase.cancelled;
  }

  bool tick() {
    if (phase != SosPhase.counting) return false;
    remaining--;
    if (remaining == 0) {
      phase = SosPhase.ready;
      return true;
    }
    return false;
  }

  bool finishNow() {
    if (phase != SosPhase.counting) return false;
    remaining = 0;
    phase = SosPhase.ready;
    return true;
  }
}

/// SMS template from EmergencyHelpView.swift:464-479. No sending occurs here.
String emergencySmsBody({
  required String name,
  required String bloodGroup,
  required String location,
  String? mapsUrl,
}) =>
    'EMERGENCY SOS: I need medical assistance!\nPatient: $name (Blood $bloodGroup)\nLocation: $location\nMaps: ${mapsUrl ?? 'Unavailable'}';

Uri emergencySmsUri(String body) =>
    Uri(scheme: 'sms', query: 'body=${Uri.encodeComponent(body)}');
