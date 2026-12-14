import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show appFlavor;

/// Build-time configuration, passed with `--dart-define`.
///
/// `API_BASE_URL` is the MediRoutine backend (Backend/server.py).
/// - Web on this PC: http://localhost:8000 (default)
/// - Android phone over USB: http://localhost:8000 after `adb reverse tcp:8000 tcp:8000` (default)
/// - Android phone over Wi-Fi: `http://PC_LAN_IP:8000`, with the backend started with `--host 0.0.0.0`
class AppConfig {
  const AppConfig._();

  static const bool backendNext = appFlavor == 'backendNext';

  static const privacyPolicyUrl =
      'https://mediroutine-next.dhruvsaroha.space/privacy';

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );

  /// A family member can publish a development tunnel address in Firestore.
  static const bool useFamilyBackend =
      kDebugMode &&
      bool.fromEnvironment('USE_FAMILY_BACKEND', defaultValue: true);
}
