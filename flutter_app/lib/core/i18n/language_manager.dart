import 'package:flutter_tts/flutter_tts.dart';

import '../../models/app_language.dart';
import 'translations.dart';
import 'medicine_script.dart';

/// `LanguageManager` (Services/LanguageManager.swift).
class LanguageManager {
  LanguageManager._();

  static final LanguageManager shared = LanguageManager._();

  FlutterTts? _tts;

  static final _catalogs = <AppLanguage, Map<String, String>>{};
  static final _patterns = <AppLanguage, List<(RegExp, String)>>{};
  static final _placeholder = RegExp(r'\{(\d+)\}');

  static final _dose = RegExp(
    r'^(\d+) (tablet|capsule|syrup|injection|drops|inhaler) • (.+)$',
  );

  static bool hasCatalog(AppLanguage language) =>
      _catalogs.containsKey(language);

  static String? bundledPhrase(String key, AppLanguage language) =>
      _catalogs[language]?[key];

  static void registerCatalog(
    AppLanguage language,
    Map<String, String> entries,
  ) {
    _catalogs[language] = entries;
    final templates =
        entries.keys.where((key) => key.contains(_placeholder)).toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    _patterns[language] = [
      for (final key in templates)
        (
          RegExp(
            '^${key.split(_placeholder).map(RegExp.escape).join("(.+?)")}\$',
            dotAll: true,
          ),
          entries[key]!,
        ),
    ];
  }

  static const _commonNames = {
    'paracetamol': 'Paracetamol',
    'metformin': 'Metformin',
    'atorvastatin': 'Atorvastatin',
    'amoxicillin': 'Amoxicillin',
    'cetirizine': 'Cetirizine',
    'omeprazole': 'Omeprazole',
    'ibuprofen': 'Ibuprofen',
  };
  static const _units = {
    'mg',
    'mcg',
    'ug',
    'g',
    'kg',
    'ml',
    'l',
    'iu',
    'meq',
    'mmol',
    'units',
    'unit',
    'w',
    'v',
  };
  static final _nameToken = RegExp(
    r'[A-Za-z]+|[\u0900-\u097f]+|[\u0980-\u09ff]+|[\u0a00-\u0a7f]+|[\u0a80-\u0aff]+|[\u0b80-\u0bff]+|[\u0c00-\u0c7f]+|[\u0c80-\u0cff]+|[\u0d00-\u0d7f]+',
  );

  /// Format a medicine name for display only. Keep strengths, units and
  /// formulation codes intact, including when attached to a number (500mg).
  static String medicineLabel(String name, AppLanguage language) {
    return name.replaceAllMapped(_nameToken, (match) {
      final word = match[0]!;
      if (word.codeUnitAt(0) >= 0x0900) {
        return MedicineScript.convertIndic(word, language);
      }
      if (language == AppLanguage.english) return word;
      final lower = word.toLowerCase();
      if (lower == 'vitamin') {
        return const [
          'Vitamin',
          'विटामिन',
          'வைட்டமின்',
          'విటమిన్',
          'ভিটামিন',
          'व्हिटॅमिन',
          'વિટામિન',
          'ವಿಟಮಿನ್',
          'വിറ്റാമിൻ',
          'ਵਿਟਾਮਿਨ',
        ][language.index];
      }
      final known = _commonNames[lower];
      if (known != null) {
        final label = _catalogs[language]?[known];
        if (label != null && label.toLowerCase() != lower) return label;
      }
      if (_units.contains(lower) ||
          (word.length <= 4 && word.toUpperCase() == word)) {
        return word;
      }
      return MedicineScript.renderWord(word, language);
    });
  }

  /// Prefer the existing reviewed phrases, then the selected locale's bundled catalog.
  static String translate(String key, AppLanguage language) {
    if (language == AppLanguage.english) return key;
    final own = kTranslations[language]?[key];
    if (own != null) return own;
    final exact = _catalogs[language]?[key];
    if (exact != null) return exact;
    final dose = _dose.firstMatch(key);
    if (dose != null) {
      final unit = translate(dose[2]!, language);
      final timing = translate(dose[3]!, language);
      return '${dose[1]} $unit \u2022 $timing';
    }
    for (final (pattern, translated)
        in _patterns[language] ?? const <(RegExp, String)>[]) {
      final match = pattern.firstMatch(key);
      if (match != null) {
        return translated.replaceAllMapped(
          _placeholder,
          (p) => match.group(int.parse(p[1]!) + 1)!,
        );
      }
    }
    return key;
  }

  /// `speak(text:language:)` (:29-47): reads the translated text in the language's voice at 0.9×
  /// the default rate, using a voice from the selected language.
  Future<void> speak(String text, AppLanguage language) async {
    final tts = _tts ??= FlutterTts();
    await tts.stop();
    final langs =
        (await tts.getLanguages as List?)
            ?.cast<Object>()
            .map((e) => e.toString())
            .toList() ??
        const [];
    final wanted = language.code.toLowerCase();
    String normalized(String tag) => tag.replaceAll('_', '-').toLowerCase();
    final same = langs.where(
      (tag) => normalized(tag).split('-').first == wanted.split('-').first,
    );
    if (same.isEmpty) return;
    final selected = same.firstWhere(
      (tag) => normalized(tag) == wanted,
      orElse: () => same.first,
    );
    if (await tts.setLanguage(selected) == 0) return;
    await tts.setSpeechRate(
      0.45,
    ); // flutter_tts default is 0.5 on Android/web; Swift uses 0.9× default
    await tts.speak(translate(text, language));
  }

  Future<void> stopSpeaking() async => _tts?.stop();
}
