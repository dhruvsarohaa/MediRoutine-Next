import '../../models/app_language.dart';

/// Offline script conversion for names that have no bundled spelling. Only
/// the display label changes. The prescription and the medicine ID stay intact.
class MedicineScript {
  static const _consonants =
      'k kh g gh ng ch chh j jh ny t th d dh n p ph b bh m y r l v sh s h';
  static const _vowels = 'a aa i ee u oo e ai o au';
  // Independent vowels, vowel marks (the inherent short a has no mark),
  // consonants in the order above, and the virama.
  static const _tables = <AppLanguage, String>{
    AppLanguage.hindi: 'अ आ इ ई उ ऊ ए ऐ ओ औ|ा ि ी ु ू े ै ो ौ|क ख ग घ ङ च छ ज झ ञ ट थ ड ध न प फ ब भ म य र ल व श स ह|्',
    AppLanguage.marathi: 'अ आ इ ई उ ऊ ए ऐ ओ औ|ा ि ी ु ू े ै ो ौ|क ख ग घ ङ च छ ज झ ञ ट थ ड ध न प फ ब भ म य र ल व श स ह|्',
    AppLanguage.tamil: 'அ ஆ இ ஈ உ ஊ ஏ ஐ ஓ ஔ|ா ி ீ ு ூ ே ை ோ ௌ|க க க க ங ச ச ஜ ஜ ஞ ட த ட த ந ப ஃப ப ப ம ய ர ல வ ஷ ஸ ஹ|்',
    AppLanguage.telugu: 'అ ఆ ఇ ఈ ఉ ఊ ఏ ఐ ఓ ఔ|ా ి ీ ు ూ ే ై ో ౌ|క ఖ గ ఘ ఙ చ ఛ జ ఝ ఞ ట థ డ ధ న ప ఫ బ భ మ య ర ల వ శ స హ|్',
    AppLanguage.bengali: 'অ আ ই ঈ উ ঊ এ ঐ ও ঔ|া ি ী ু ূ ে ৈ ো ৌ|ক খ গ ঘ ঙ চ ছ জ ঝ ঞ ট থ ড ধ ন প ফ ব ভ ম য র ল ভ শ স হ|্',
    AppLanguage.gujarati: 'અ આ ઇ ઈ ઉ ઊ એ ઐ ઓ ઔ|ા િ ી ુ ૂ ે ૈ ો ૌ|ક ખ ગ ઘ ઙ ચ છ જ ઝ ઞ ટ થ ડ ધ ન પ ફ બ ભ મ ય ર લ વ શ સ હ|્',
    AppLanguage.kannada: 'ಅ ಆ ಇ ಈ ಉ ಊ ಏ ಐ ಓ ಔ|ಾ ಿ ೀ ು ೂ ೇ ೈ ೋ ೌ|ಕ ಖ ಗ ಘ ಙ ಚ ಛ ಜ ಝ ಞ ಟ ಥ ಡ ಧ ನ ಪ ಫ ಬ ಭ ಮ ಯ ರ ಲ ವ ಶ ಸ ಹ|್',
    AppLanguage.malayalam: 'അ ആ ഇ ഈ ഉ ഊ ഏ ഐ ഓ ഔ|ാ ി ീ ു ൂ േ ൈ ോ ൌ|ക ഖ ഗ ഘ ങ ച ഛ ജ ഝ ഞ ട ഥ ഡ ധ ന പ ഫ ബ ഭ മ യ ര ല വ ശ സ ഹ|്',
    AppLanguage.punjabi: 'ਅ ਆ ਇ ਈ ਉ ਊ ਏ ਐ ਓ ਔ|ਾ ਿ ੀ ੁ ੂ ੇ ੈ ੋ ੌ|ਕ ਖ ਗ ਘ ਙ ਚ ਛ ਜ ਝ ਞ ਟ ਥ ਡ ਧ ਨ ਪ ਫ ਬ ਭ ਮ ਯ ਰ ਲ ਵ ਸ਼ ਸ ਹ|੍',
  };

  static final _scripts = _tables.map((language, table) {
    final parts = table.split('|');
    Map<String, String> pair(String keys, String values) =>
        Map.fromIterables(keys.split(' '), values.split(' '));
    return MapEntry(language, (
      vowel: pair(_vowels, parts[0]),
      mark: pair(_vowels, ' ${parts[1]}'),
      consonant: pair(_consonants, parts[2]),
      virama: parts[3],
    ));
  });

  // The supported Indic scripts occupy coordinated 128-character Unicode
  // blocks. Each consonant carries an inherent vowel unless a mark replaces it.
  static const _blocks = {
    0x0900: AppLanguage.hindi,
    0x0980: AppLanguage.bengali,
    0x0a00: AppLanguage.punjabi,
    0x0a80: AppLanguage.gujarati,
    0x0b80: AppLanguage.tamil,
    0x0c00: AppLanguage.telugu,
    0x0c80: AppLanguage.kannada,
    0x0d00: AppLanguage.malayalam,
  };
  static const _consonantSounds = [
    'k',
    'kh',
    'g',
    'gh',
    'ng',
    'ch',
    'chh',
    'j',
    'jh',
    'ny',
    't',
    'th',
    'd',
    'dh',
    'n',
    't',
    'th',
    'd',
    'dh',
    'n',
    'n',
    'p',
    'ph',
    'b',
    'bh',
    'm',
    'y',
    'r',
    'r',
    'l',
    'l',
    'l',
    'v',
    'sh',
    'sh',
    's',
    'h',
  ];
  static const _vowelSounds = {
    5: 'a',
    6: 'aa',
    7: 'i',
    8: 'ee',
    9: 'u',
    10: 'oo',
    11: 'ri',
    12: 'li',
    13: 'e',
    14: 'e',
    15: 'e',
    16: 'ai',
    17: 'o',
    18: 'o',
    19: 'o',
    20: 'au',
  };
  static const _markSounds = {
    0x3e: 'aa',
    0x3f: 'i',
    0x40: 'ee',
    0x41: 'u',
    0x42: 'oo',
    0x43: 'ri',
    0x44: 'ri',
    0x45: 'e',
    0x46: 'e',
    0x47: 'e',
    0x48: 'ai',
    0x49: 'o',
    0x4a: 'o',
    0x4b: 'o',
    0x4c: 'au',
    0x4d: '',
  };
  static String convertIndic(String word, AppLanguage target) {
    final base = word.codeUnitAt(0) & ~0x7f;
    final source = _blocks[base];
    if (source == null ||
        source == target ||
        (source == AppLanguage.hindi && target == AppLanguage.marathi)) {
      return word;
    }
    final out = StringBuffer();
    var inherent = false;
    for (final rune in word.runes) {
      final offset = rune - base;
      final mark = _markSounds[offset];
      if (mark != null) {
        out.write(mark);
        inherent = false;
        continue;
      }
      if (offset == 0x3c) continue; // nukta modifies the preceding consonant
      if (inherent) out.write('a');
      inherent = offset >= 0x15 && offset <= 0x39;
      if (inherent) {
        out.write(_consonantSounds[offset - 0x15]);
      } else {
        out.write(
          _vowelSounds[offset] ??
              switch (offset) {
                1 || 2 => 'n',
                3 => 'h',
                _ => String.fromCharCode(rune),
              },
        );
      }
    }
    final roman = out.toString();
    return target == AppLanguage.english ? roman : renderWord(roman, target);
  }

  static final _sounds = RegExp(
    r'chh|kh|gh|ch|jh|th|dh|ph|bh|sh|ng|ny|aa|ee|oo|ai|au|.',
  );
  static String renderWord(String word, AppLanguage language) {
    final script = _scripts[language];
    if (script == null) return word;
    final sounds = word
        .toLowerCase()
        .replaceAll(RegExp(r'c(?=[eiy])'), 's')
        .replaceAll('ck', 'k')
        .replaceAll(RegExp('c(?!h)'), 'k')
        .replaceAll('qu', 'kv')
        .replaceAll('q', 'k')
        .replaceAll('x', 'ks')
        .replaceAll('w', 'v')
        .replaceAll('f', 'ph')
        .replaceAll('z', 'j');
    final out = StringBuffer();
    var pending = false;
    for (final match in _sounds.allMatches(sounds)) {
      final sound = match[0]!;
      if (script.vowel.containsKey(sound)) {
        out.write(pending ? script.mark[sound] : script.vowel[sound]);
        pending = false;
      } else {
        if (pending) out.write(script.virama);
        final consonant = script.consonant[sound];
        out.write(consonant ?? sound);
        pending = consonant != null;
      }
    }
    if (pending) out.write(script.virama);
    return out.toString();
  }
}
