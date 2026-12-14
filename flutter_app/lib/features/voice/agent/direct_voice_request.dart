import 'package:material_ui/material_ui.dart' show Locale;

import '../../../core/i18n/language_manager.dart';
import '../../../core/i18n/ui_text.dart';
import '../../../core/sync/sync_service.dart';
import '../../../models/app_language.dart';
import '../../../models/medicine.dart';

final _familyInvite = RegExp(
  r'(?:\bjoin\s+(?:(?:a|my|an existing)\s+)?family\s+(?:(?:with|using)\s+)?(?:code\s+)?|'
  r'\b(?:family|invite)\s+code\s*|कोड\s*|કોડ\s*|ਕੋਡ\s*|কোড\s*|குறியீடு\s*|కోడ్\s*|ಕೋಡ್\s*|കോഡ്\s*)'
  r'[:=]?\s*([A-HJ-NP-Z2-9](?:[\s-]?[A-HJ-NP-Z2-9]){7})(?![A-Z0-9])',
  caseSensitive: false,
);

String? familyInviteInRequest(String question) {
  final matches = _familyInvite.allMatches(question).toList();
  return matches.length == 1 ? normalizeFamilyCode(matches.single[1]!) : null;
}

String redactFamilyInvite(String question) =>
    question.replaceAllMapped(_familyInvite, (match) {
      final phrase = match[0]!;
      return '${phrase.substring(0, phrase.length - match[1]!.length)}[code]';
    });

bool mentionsPhoneNumber(String question, String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return RegExp(r'(?<!\d)\+?\d[0-9 ()-]{5,19}\d(?!\d)')
      .allMatches(_normalize(question))
      .any((match) => match[0]!.replaceAll(RegExp(r'\D'), '') == digits);
}

const _evidenceScripts = <(int, AppLanguage)>[
  (0x0900, AppLanguage.hindi),
  (0x0900, AppLanguage.marathi),
  (0x0980, AppLanguage.bengali),
  (0x0a00, AppLanguage.punjabi),
  (0x0a80, AppLanguage.gujarati),
  (0x0b80, AppLanguage.tamil),
  (0x0c00, AppLanguage.telugu),
  (0x0c80, AppLanguage.kannada),
  (0x0d00, AppLanguage.malayalam),
];

List<AppLanguage> _evidenceLanguages(String question) {
  final blocks = question.runes.map((rune) => rune & ~0x7f).toSet();
  return [
    for (final (block, language) in _evidenceScripts)
      if (blocks.contains(block)) language,
  ];
}

/// The spoken language can differ from the app's selected reply language.
Future<void> loadMedicineEvidence(String question) async {
  await Future.wait([
    for (final language in _evidenceLanguages(question))
      if (!LanguageManager.hasCatalog(language))
        const AppCopyDelegate().load(Locale(language.code.split('-').first)),
  ]);
}

Set<String> _variants(String key, List<AppLanguage> languages) => {
  _normalize(key),
  for (final language in languages)
    _normalize(LanguageManager.translate(key, language)),
  for (final language in languages)
    if (LanguageManager.bundledPhrase(key, language) case final alias?)
      _normalize(alias),
};

const _quantityWords = <AppLanguage, (String, String)>{
  AppLanguage.hindi: ('एक', 'दो'),
  AppLanguage.marathi: ('एक', 'दोन'),
  AppLanguage.bengali: ('এক', 'দুই'),
  AppLanguage.punjabi: ('ਇੱਕ', 'ਦੋ'),
  AppLanguage.gujarati: ('એક', 'બે'),
  AppLanguage.tamil: ('ஒரு', 'இரண்டு'),
  AppLanguage.telugu: ('ఒక', 'రెండు'),
  AppLanguage.kannada: ('ಒಂದು', 'ಎರಡು'),
  AppLanguage.malayalam: ('ഒരു', 'രണ്ട്'),
};

Set<String> _formVariants(String form, List<AppLanguage> languages) => {
  ..._variants(form, languages),
  '${form}s',
  if (form == 'tablet' && languages.contains(AppLanguage.hindi)) 'गोली',
};

String _normalizeStrength(String text) =>
    _normalize(text)
        .replaceAll(RegExp(r'\bmilligrams?\b'), 'mg')
        .replaceAll('मिलीग्राम', 'mg')
        .replaceAll('एमजी', 'mg')
        .replaceAll('मिलिग्रॅम', 'mg')
        .replaceAll(RegExp(r'(?<=\d) (?=[a-z])'), '')
        .replaceAll(RegExp(r'\s*/\s*'), '/');

bool _hasStrength(String text, String dosage) => RegExp(
  r'(?<![\p{L}\p{M}0-9.,/–-])' +
      RegExp.escape(_normalizeStrength(dosage)) +
      r'(?![\p{L}\p{M}0-9/–-])',
  unicode: true,
).hasMatch(_normalizeStrength(text));

String? _normalizeClockWords(String text, List<AppLanguage> languages) {
  final morning = _variants('morning', languages);
  final night = _variants('night', languages);
  final late = {
    ..._variants('afternoon', languages),
    ..._variants('evening', languages),
    ...night,
  };
  final terms = {...morning, ...late}.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final prefix = RegExp(
    r'(?<![\p{L}\p{M}0-9])(' + terms.map(RegExp.escape).join('|') + r')\s+(?:at\s+)?([0-9]{1,2})(?::([0-9]{2}))?(?![0-9:])(?:\s*([ap])\.?\s*m\.?(?![a-z]))?',
    unicode: true,
  );
  var ambiguous = false;
  final normalized = text.replaceAllMapped(prefix, (match) {
    final hour = int.parse(match[2]!);
    final part = morning.contains(match[1]) ? 'a' : 'p';
    if (hour < 1 ||
        hour > 12 ||
        hour == 12 ||
        (night.contains(match[1]) && hour < 6) ||
        (match[4] != null && match[4] != part)) {
      ambiguous = true;
      return match[0]!;
    }
    final minute = match[3] ?? '00';
    return '$hour:$minute $part'
        'm';
  });
  return ambiguous ? null : normalized;
}

/// A direct command can skip the extra acknowledgement only when the app can
/// verify its schedule against the current utterance.
String _normalize(String text) {
  const digits =
      '०१२३४५६७८९০১২৩৪৫৬৭৮৯૦૧૨૩૪૫૬૭૮૯੦੧੨੩੪੫੬੭੮੯೦೧೨೩೪೫೬೭೮೯൦൧൨൩൪൫൬൭൮൯௦௧௨௩௪௫௬௭௮௯౦౧౨౩౪౫౬౭౮౯';
  return text
      .toLowerCase()
      .replaceAllMapped(
        RegExp('[$digits]'),
        (match) => (digits.indexOf(match[0]!) % 10).toString(),
      )
      .replaceAll(RegExp(r'[’\u00a0]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

bool _has(String text, String phrase, {bool atStart = false}) {
  if (phrase.isEmpty) return false;
  return RegExp(
    (atStart ? '^' : r'(^|[^\p{L}\p{M}0-9])') +
        RegExp.escape(phrase) +
        r'(?=$|[^\p{L}\p{M}0-9])',
    unicode: true,
  ).hasMatch(text);
}

bool mentionsProfile(String question, String name) =>
    _has(_normalize(question), _normalize(name));

String normalizeVoiceText(String text) => _normalize(text);

bool mentionsLocalizedLabel(
  String question,
  String label, [
  List<String> aliases = const [],
]) => [
  ..._variants(label, _evidenceLanguages(question)),
  ...aliases,
].any((name) => _has(_normalize(question), name));

List<double> spokenVitalValues(String question) =>
    RegExp(r'[+-]?\d+(?:\.\d+)?')
        .allMatches(_normalize(question))
        .map((match) => double.parse(match[0]!))
        .toList();

bool mentionsLocalizedVaultName(String question, String name) {
  if (_evidenceLanguages(question).isEmpty) return false;

  // Gurmukhi ਸ਼ can arrive from transcription as ਸ followed by a nukta.
  String spelling(String text) => _normalize(
    LanguageManager.medicineLabel(
      text.replaceAll('ਸ\u0a3c', 'ਸ਼'),
      AppLanguage.english,
    ),
  ).replaceAll('aa', 'a').replaceAll('ee', 'i').replaceAll('oo', 'u');

  return _has(spelling(question), spelling(name));
}

const _familyPossessives = <AppLanguage, List<String>>{
  AppLanguage.hindi: ['मेरी', 'मेरे', 'मेरा'],
  AppLanguage.marathi: ['माझी', 'माझे', 'माझा', 'माझ्या'],
  AppLanguage.bengali: ['আমার'],
  AppLanguage.punjabi: ['ਮੇਰੀ', 'ਮੇਰੇ', 'ਮੇਰਾ'],
  AppLanguage.gujarati: ['મારી', 'મારા', 'મારું'],
  AppLanguage.tamil: ['என்', 'எனது'],
  AppLanguage.telugu: ['నా'],
  AppLanguage.kannada: ['ನನ್ನ'],
  AppLanguage.malayalam: ['എന്റെ'],
};

bool mentionsLocalizedVaultRelation(String question, String relation) {
  final text = _normalize(question);
  for (final language in _evidenceLanguages(question)) {
    final variants = _variants(relation, [language])
      ..remove(_normalize(relation));
    if ((_familyPossessives[language] ?? const []).any(
      (prefix) => variants.any((role) => _has(text, '$prefix $role')),
    )) {
      return true;
    }
  }
  return false;
}

bool mentionsLocalizedOwnRecords(String question) => _variants(
  'My records',
  _evidenceLanguages(question),
).any((phrase) => _has(_normalize(question), phrase));

/// The scanner opens a native source directly only when the utterance names one.
bool negatesVoiceAction(String question) {
  const negative = [
    'do not',
    'don\'t',
    'not',
    'without',
    'नहीं',
    'मत',
    'नको',
    'না',
    'ਨਹੀਂ',
    'નહીં',
    'வேண்டாம்',
    'இல்லாமல்',
    'వద్దు',
    'ಬೇಡ',
    'വേണ്ട',
  ];
  return negative.any((word) => _has(_normalize(question), word));
}

bool? requestedScannerCamera(String question) {
  if (negatesVoiceAction(question)) return null;
  final text = _normalize(question);

  const cameraWords = [
    'camera',
    'कैमरा',
    'कैमरे',
    'कॅमेरा',
    'कॅमेराद्वारे',
    'ক্যামেরা',
    'ক্যামেরার',
    'ਕੈਮਰਾ',
    'ਕੈਮਰੇ',
    'કેમેરા',
    'કેમેરાથી',
    'கேமரா',
    'கேமராவில்',
    'కెమెరా',
    'కెమెరాతో',
    'ಕ್ಯಾಮೆರಾ',
    'ಕ್ಯಾಮೆರಾದಿಂದ',
    'ക്യാമറ',
    'ക്യാമറയിൽ',
  ];
  const galleryWords = [
    'gallery',
    'from my photos',
    'or photos',
    'गैलरी',
    'गॅलरी',
    'গ্যালারি',
    'ਗੈਲਰੀ',
    'ગેલેરી',
    'ગૅલેરી',
    'கேலரி',
    'గ్యాలరీ',
    'ಗ್ಯಾಲರಿ',
    'ഗാലറി',
    'ഗ്യാലറി',
  ];
  final camera = cameraWords.any((word) => _has(text, word));
  final gallery =
      galleryWords.any((word) => _has(text, word)) ||
      _variants(
        'From Photos',
        _evidenceLanguages(question),
      ).any((word) => _has(text, word));
  return camera == gallery ? null : camera;
}

bool mentionsMedicine(
  String question,
  Medicine medicine, {
  bool atStart = false,
}) {
  final spoken = _normalizeStrength(question);
  final name = _normalizeStrength(medicine.name);
  final strength = _normalizeStrength(medicine.dosage);
  final suffix = ' $strength';
  final label = strength.isNotEmpty && name.endsWith(suffix)
      ? name.substring(0, name.length - suffix.length)
      : name;
  return _has(spoken, name, atStart: atStart) ||
      _has(spoken, label, atStart: atStart);
}

bool mentionsRelationship(String question, String relation) {
  final role = _normalize(relation);
  if (role.isEmpty || role == 'you' || role == 'family') return false;
  return RegExp(
    r'\bmy ' + RegExp.escape(role) + r'(?![\p{L}\p{M}0-9-]| in law\b)',
    unicode: true,
  ).hasMatch(_normalize(question));
}

bool refersToAnotherPerson(String question) => RegExp(
  r'\bmy (?:mom|mum|mother|dad|father|brother|sister|daughter|son|child|wife|husband|'
  r'partner|grandmother|grandfather|aunt|uncle|cousin|friend|parent|guardian|neighbor|neighbour)\b',
).hasMatch(_normalize(question));

bool explicitlyRequestsOwnMedicines(
  String question,
  Iterable<Medicine> medicines,
) {
  final text = _normalize(question);
  if (refersToAnotherPerson(text)) return false;
  if (RegExp(r'\bfor (?:me|myself|my own profile)\b').hasMatch(text) &&
      !RegExp(
        r'\b(?:not for|except for|instead of) (?:me|myself|my own profile)\b',
      ).hasMatch(text)) {
    return true;
  }
  final time = RegExp(
    r'^(?:\d{1,2}(?::\d{2})?(?:\s*[ap]\.?\s*m\.?)?|morning|afternoon|evening|night)\s+',
  );
  final ownSubjects = RegExp(
    r'^(?:dose|doses|meds|medications|medicine schedule|scheduled doses|schedule|medicine stock|appointments?|bookings?)\b',
  );
  for (final possessive in RegExp(r'\bmy(?: own)? ').allMatches(text)) {
    final subject = text.substring(possessive.end).replaceFirst(time, '');
    if (ownSubjects.hasMatch(subject) ||
        medicines.any(
          (medicine) => mentionsMedicine(subject, medicine, atStart: true),
        )) {
      return true;
    }
  }
  return false;
}

bool bookingTimeWasSpoken(String question, DateTime date, DateTime now) {
  final text = _normalize(question);
  final clockText = _normalizeClockWords(text, _evidenceLanguages(question));
  if (clockText == null) return false;
  final times = _spokenTimes(clockText);
  if (times.length != 1 || times.single != (date.hour, date.minute)) {
    return false;
  }
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final day = DateTime(date.year, date.month, date.day);
  final month = const [
    'january',
    'february',
    'march',
    'april',
    'may',
    'june',
    'july',
    'august',
    'september',
    'october',
    'november',
    'december',
  ][date.month - 1];
  final number = '${date.day}(?:st|nd|rd|th)?';
  final namedDate = RegExp(
    '\\b(?:$number (?:of )?$month|$month $number)(?:,? (20[0-9]{2}))?\\b',
  ).allMatches(text).toList();
  return (day == DateTime(now.year, now.month, now.day) &&
          _has(text, 'today')) ||
      (day == tomorrow && _has(text, 'tomorrow')) ||
      _has(text, _dateLabel(date)) ||
      (namedDate.length == 1 &&
          (int.tryParse(namedDate.single[1] ?? '') ?? now.year) == date.year);
}

String _dateLabel(DateTime date) => date.toIso8601String().split('T').first;

bool authorizesDoseUpdate(
  String question, {
  required bool taken,
  required bool multiple,
  required bool wholeFamily,
  required int count,
  (int, int)? doseTime,
  bool timeRequired = false,
}) {
  final spoken = _normalize(question);
  final undo = RegExp(
    r'^(?:(?:please|can you|could you) )?(?:(?:mark|set)\b.*\b(?:as|to) (?:not taken|pending)\b|unmark\b)|'
    r'नहीं ली.*मार्क|लंबित.*मार्क',
  );
  final positive = RegExp(
    r'^(?:(?:please|can you|could you) )?(?:mark|set)\b.*\b(taken|complete|done)\b|^i (?:took|have taken)\b|'
    r'लिया.*मार्क|ले ली.*मार्क|নিয়েছি.*চিহ্নিত|લીધી.*ચિહ્નિત|'
    r'ਲਈ.*ਨਿਸ਼ਾਨ|எடுத்த.*குறி|తీసుకున్న.*గుర్తు|ತೆಗೆದುಕೊಂಡ.*ಗುರುತಿಸಿ|കഴിച്ചു.*അടയാള',
  );
  if (taken
      ? undo.hasMatch(spoken) || !positive.hasMatch(spoken)
      : !undo.hasMatch(spoken)) {
    return false;
  }
  final affirmative = taken
      ? spoken
      : spoken.replaceAll('not taken', 'pending');
  if (_uncertain.hasMatch(affirmative) ||
      RegExp(r'\b(yesterday|except|excluding|other than)\b').hasMatch(spoken)) {
    return false;
  }
  final languages = _evidenceLanguages(question);
  final all = {
    ..._variants('All', languages),
    if (count == 2) 'both',
    'सभी',
    'सारी',
    'सब',
  };
  if (multiple && !all.any((word) => _has(spoken, word))) return false;
  if (wholeFamily &&
      !RegExp(
        r'\b(?:whole family|entire family|all family|everyone)\b|पूरे परिवार|घर के सभी',
      ).hasMatch(spoken)) {
    return false;
  }
  final clockText = _normalizeClockWords(spoken, languages);
  if (clockText == null) return false;
  final times = _spokenTimes(clockText);
  if (multiple) {
    final dayParts = {
      for (final label in ['morning', 'afternoon', 'evening', 'night'])
        ..._variants(label, languages),
    };
    return times.isEmpty && !dayParts.any((part) => _has(spoken, part));
  }
  return times.isEmpty
      ? !timeRequired
      : times.length == 1 && times.single == doseTime;
}

bool authorizesStockRefill(String question, int amount) {
  final spoken = _normalize(question);
  if (_uncertain.hasMatch(spoken)) return false;
  final action = RegExp(
    r'\b(refill|restock)\b|\badd\b.*\bstock\b|स्टॉक.*जोड़|रिफिल|'
    r'স্টক.*যোগ|સ્ટોક.*ઉમેર|ਸਟਾਕ.*ਸ਼ਾਮਲ|இருப்பு.*சேர்|స్టాక్.*జోడించ|'
    r'ಸ್ಟಾಕ್.*ಸೇರಿಸಿ|സ്റ്റോക്ക്.*ചേർക്ക',
  );
  // Read the quantity next to the stock unit. A strength in mg is separate.
  final languages = _evidenceLanguages(question);
  final units = {
    for (final form in MedicineForm.values)
      ..._formVariants(form.value, languages),
    'units',
    'pills',
    'गोली',
    'गोलियां',
    'गोलियाँ',
  }.map(RegExp.escape).join('|');
  final counts = RegExp(
    r'(?<![\p{L}\p{M}0-9.,/–-])([0-9]+) '
    '($units)'
    r'(?![\p{L}\p{M}0-9])',
    unicode: true,
  ).allMatches(spoken).map((match) => int.tryParse(match[1]!)).toSet();
  return action.hasMatch(spoken) &&
      counts.length == 1 &&
      counts.single == amount;
}

final _directSchedule = RegExp(
  r'^(?:(?:please|can you|could you) )?schedules\b|'
  r'\b(schedule|add|set (?:a |my )?reminder|remind me to take)\b|'
  r'शेड्यूल|जोड़|याद दिला|वेळ ठरव|जोड|নির্ধারণ|যোগ কর|ઉમેર|સમય નક્કી|ਸ਼ਾਮਲ ਕਰ|'
  r'சேர்க்க|நினைவூட்டு|షెడ్యూల్|జోడించ|ಸೇರಿಸಿ|ನೆನಪಿಸಿ|സമയം നിശ്ചയി|ചേർക്ക',
  unicode: true,
);

final _uncertain = RegExp(
  r"\b(not|never|don.t|could i|can i|should i|what if|how (?:to|(?:do|can) i)|example|instead|only today|tomorrow|weekly|alternate days|or)\b"
  r"|मत |नहीं|उदाहरण|नको|করো না|করবেন না|કરશો નહીં|ਨਾ ਕਰੋ|வேண்டாம்|వద్దు|ಬೇಡ|വേണ്ട",
  unicode: true,
);

Set<(int, int)> _spokenTimes(String text) {
  final time = RegExp(
    r'(?<![0-9:])([0-9]{1,2})(?::([0-9]{2}))?\s*([ap])\.?\s*m\.?(?![a-z])'
    r'|(?<![0-9:])([0-9]{1,2}):([0-9]{2})(?![0-9:])',
  );
  return {
    for (final m in time.allMatches(text))
      if (m[3] != null && int.parse(m[1]!) >= 1 && int.parse(m[1]!) <= 12)
        (int.parse(m[1]!) % 12 + (m[3] == 'p' ? 12 : 0), int.parse(m[2] ?? '0'))
      else if (m[4] != null)
        (int.parse(m[4]!), int.parse(m[5]!)),
  };
}

bool authorizesMedicineSchedule(
  String question, {
  required String name,
  required String dosage,
  required int quantity,
  required String form,
  required String mealTiming,
  required Set<(int, int)> times,
  String? otherPatient,
}) {
  final text = _normalize(question);
  if (!_directSchedule.hasMatch(text) || _uncertain.hasMatch(text)) {
    return false;
  }
  if (!_has(text, _normalize(name)) || !_hasStrength(text, dosage)) {
    return false;
  }
  final languages = _evidenceLanguages(question);
  final clockText = _normalizeClockWords(text, languages);
  if (clockText == null) return false;
  const numbers = ['zero', 'one', 'two', 'three', 'four', 'five'];
  final quantities = {
    '$quantity',
    if (quantity < numbers.length) numbers[quantity],
    for (final language in languages)
      if (_quantityWords[language] case final words?)
        if (quantity == 1) words.$1 else if (quantity == 2) words.$2,
  };
  final allQuantityWords = {
    ...numbers,
    for (final language in languages)
      if (_quantityWords[language] case final words?) ...[words.$1, words.$2],
  };
  final allForms = {
    for (final candidate in MedicineForm.values)
      ..._formVariants(candidate.value, languages),
  };
  final forms = _formVariants(form, languages);
  final quantityPattern = allQuantityWords.map(RegExp.escape).join('|');
  final formPattern = allForms.map(RegExp.escape).join('|');
  final doseMentions = RegExp(
    r'(?<![\p{L}\p{M}0-9.,/–-])'
    '([0-9]+|$quantityPattern) ($formPattern)'
    r'(?![\p{L}\p{M}0-9])',
    unicode: true,
  ).allMatches(text);
  final mealMentions = MealTiming.values.where((timing) {
    final phrases = {
      ..._variants(timing.value, languages),
      ..._variants(timing.value.toLowerCase(), languages),
    };
    return phrases.any((phrase) => _has(text, phrase));
  });
  final requestedTimes = _spokenTimes(clockText);
  return doseMentions.isNotEmpty &&
      doseMentions.every(
        (mention) =>
            quantities.contains(mention[1]) && forms.contains(mention[2]),
      ) &&
      mealMentions.length == 1 &&
      mealMentions.single.value == mealTiming &&
      (otherPatient == null || _has(text, _normalize(otherPatient))) &&
      requestedTimes.length == times.length &&
      requestedTimes.containsAll(times);
}

bool authorizesMedicalHistoryQr(String question, {String? otherPatient}) {
  final text = _normalize(question);
  return !_uncertain.hasMatch(text) &&
      RegExp(r'\bqr\b|क्यूआर|কিউআর|க்யூஆர்|క్యూఆర్|ಕ್ಯೂಆರ್|ക്യുആർ')
          .hasMatch(text) &&
      RegExp(
        r'\b(create|make|generate|prepare|show|share)\b|बना|तैयार|তৈরি|બનાવ|ਬਣਾ|உருவாக்க|సృష్టించ|ರಚಿಸು|തയ്യാറാക്ക',
      ).hasMatch(text) &&
      (otherPatient == null || _has(text, _normalize(otherPatient)));
}
