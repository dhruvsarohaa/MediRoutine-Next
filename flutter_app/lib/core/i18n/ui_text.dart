import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_language.dart';
import 'language_manager.dart';

class AppCopyDelegate extends LocalizationsDelegate<AppLanguage> {
  const AppCopyDelegate();

  @override
  bool isSupported(Locale locale) => AppLanguage.values.any(
    (l) => l.code.split('-').first == locale.languageCode,
  );

  @override
  Future<AppLanguage> load(Locale locale) {
    final language = AppLanguage.values.firstWhere(
      (l) => l.code.split('-').first == locale.languageCode,
    );
    if (language == AppLanguage.english ||
        LanguageManager.hasCatalog(language)) {
      return SynchronousFuture(language);
    }
    return _loadCatalog(locale, language);
  }

  Future<AppLanguage> _loadCatalog(Locale locale, AppLanguage language) async {
    final json = await rootBundle.loadString(
      'assets/i18n/${locale.languageCode}.json',
    );
    LanguageManager.registerCatalog(
      language,
      Map<String, String>.from(jsonDecode(json) as Map),
    );
    return language;
  }

  @override
  bool shouldReload(AppCopyDelegate old) => false;
}

String uiDateLocale(BuildContext context) {
  final code = Localizations.localeOf(context).languageCode;
  return code == 'en' ? 'en_US' : code;
}

String medicineText(BuildContext context, String source) =>
    LanguageManager.medicineLabel(
      source,
      Localizations.of<AppLanguage>(context, AppLanguage) ??
          AppLanguage.english,
    );

String uiCopy(BuildContext context, String source) => LanguageManager.translate(
  source,
  Localizations.of<AppLanguage>(context, AppLanguage) ?? AppLanguage.english,
);

/// App-owned copy. User-entered names, transcripts and provider replies use Text directly.
class UiText extends StatelessWidget {
  const UiText(
    this.source, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textScaler,
  });

  final String source;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;
  final TextScaler? textScaler;

  @override
  Widget build(BuildContext context) => Text(
    uiCopy(context, source),
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    textAlign: textAlign,
    softWrap: softWrap,
    textScaler: textScaler,
  );
}
