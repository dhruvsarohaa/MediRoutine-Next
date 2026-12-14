import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/i18n/language_manager.dart';
import 'package:mediroutine/core/i18n/translations.dart';
import 'package:mediroutine/models/app_language.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'generated tables match LanguageManager.swift (227 phrases, 9 languages)',
    () {
      final counts = {
        for (final e in kTranslations.entries) e.key: e.value.length,
      };
      expect(counts, {
        AppLanguage.hindi: 48,
        AppLanguage.tamil: 30,
        AppLanguage.telugu: 30,
        AppLanguage.bengali: 29,
        AppLanguage.marathi: 29,
        AppLanguage.gujarati: 20,
        AppLanguage.kannada: 17,
        AppLanguage.malayalam: 12,
        AppLanguage.punjabi: 12,
      });
      expect(
        kTranslations[AppLanguage.hindi]!['Medicine Schedule'],
        'दवाओं का शेड्यूल',
      );
    },
  );

  group('translate fallback (LanguageManager.swift:13-26)', () {
    test('English returns the key', () {
      expect(
        LanguageManager.translate('Medicine Schedule', AppLanguage.english),
        'Medicine Schedule',
      );
    });
    test('own table first', () {
      expect(
        LanguageManager.translate('Medicine Schedule', AppLanguage.tamil),
        'மருந்து அட்டவணை',
      );
    });
    test('an unloaded language never silently switches to Hindi', () {
      // Gujarati has no "Never miss a dose"
      expect(
        kTranslations[AppLanguage.gujarati]!.containsKey('Never miss a dose'),
        isFalse,
      );
      expect(
        LanguageManager.translate('Never miss a dose', AppLanguage.gujarati),
        'Never miss a dose',
      );
    });
    test('missing everywhere -> key', () {
      expect(
        LanguageManager.translate('Take All', AppLanguage.punjabi),
        'Take All',
      );
    });
  });

  test(
    'all selectable languages bundle matching strings and interpolation slots',
    () async {
      Set<String>? expected;
      final token = RegExp(r'\{\d+\}');
      for (final language in AppLanguage.values.where(
        (v) => v != AppLanguage.english,
      )) {
        final locale = language.code.split('-').first;
        final raw = await rootBundle.loadString('assets/i18n/$locale.json');
        final strings = Map<String, String>.from(jsonDecode(raw) as Map);
        expected ??= strings.keys.toSet();
        expect(strings.keys.toSet(), expected, reason: locale);
        for (final entry in strings.entries) {
          List<String> slots(String text) =>
              token.allMatches(text).map((m) => m[0]!).toList()..sort();
          expect(
            slots(entry.value),
            slots(entry.key),
            reason: '$locale: ${entry.key}',
          );
          expect(entry.value.trim(), isNotEmpty);
        }
        for (final key in [
          'Ask Voice',
          'Good Afternoon',
          '1 profile',
          'Choose the exact patient profile.',
          'QR link revoked.',
        ]) {
          expect(
            strings[key],
            isNot(anyOf(isNull, key)),
            reason: '$locale: $key',
          );
        }
      }
    },
  );

  test('medicine display preserves strengths and formulation codes in all languages', () {
    for (final language in AppLanguage.values) {
      final text = LanguageManager.medicineLabel(
        'Zydora XR 12.5 mg/5 mL',
        language,
      );
      expect(text.endsWith(' XR 12.5 mg/5 mL'), isTrue);
      expect(text.startsWith('Zydora'), language == AppLanguage.english);
      expect(
        LanguageManager.medicineLabel('Vitamin D3 1000 IU', language),
        endsWith(' D3 1000 IU'),
      );
    }
    expect(
      LanguageManager.medicineLabel('मेटफॉर्मिन 500 mg', AppLanguage.hindi),
      'मेटफॉर्मिन 500 mg',
    );
    expect(
      LanguageManager.medicineLabel('किरण 5 mg', AppLanguage.english),
      'kiran 5 mg',
    );
  });

  test('greeting hours <12 / <17 / else (DataStore.swift:206-215)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    String at(int hour, [AppLanguage lang = AppLanguage.english]) {
      final s = AppStore(prefs, clock: () => DateTime(2026, 10, 27, hour))
        ..load();
      s.currentLanguage = lang;
      return s.greeting();
    }

    expect(at(11), 'Good Morning');
    expect(at(12), 'Good Afternoon');
    expect(at(16), 'Good Afternoon');
    expect(at(17), 'Good Evening');
    expect(at(9, AppLanguage.hindi), 'शुभ प्रभात');
  });

  test('preferences persist under the Swift keys', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = AppStore(prefs)..load();
    expect(
      (s.isDarkMode, s.currentLanguage, s.userName),
      (false, AppLanguage.english, ''),
    );

    s.isDarkMode = true;
    s.currentLanguage = AppLanguage.marathi;
    expect(prefs.getBool('mr_isDarkMode'), isTrue);
    expect(prefs.getString('mr_language'), 'मराठी (Marathi)');

    final reopened = AppStore(prefs)..load();
    expect(
      (reopened.isDarkMode, reopened.currentLanguage),
      (true, AppLanguage.marathi),
    );
  });
}
