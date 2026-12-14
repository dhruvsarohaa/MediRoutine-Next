import 'package:flutter/services.dart';

import '../../core/i18n/language_manager.dart';
import '../../models/app_language.dart';

/// Android notification channels play the alert sound. Other supported platforms use
/// Flutter's platform alert sound here, followed by the existing language/TTS service.
Future<void> playReminderAlert(
  String medicineName,
  AppLanguage language, {
  bool playChime = true,
}) async {
  if (playChime) {
    try {
      await SystemSound.play(SystemSoundType.alert);
    } on Object {
      // Speech remains available if the platform does not provide an alert sound.
    }
  }
  try {
    await LanguageManager.shared.speak(
      'Medicine reminder. Time to take ${LanguageManager.medicineLabel(medicineName, language)}.',
      language,
    );
  } on Object {
    // The notification itself remains available if a voice is not installed.
  }
}
