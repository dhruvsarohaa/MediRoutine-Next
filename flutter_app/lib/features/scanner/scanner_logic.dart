import 'dart:typed_data';

/// Dose slots from a written frequency (`OD`, `BD`, `TDS`, `1-0-1`, `SOS`...), the same rules as
/// `slots_from_frequency` in `Backend/vision.py`. Used when the user edits a medicine. Returns null
/// when the text is not a known pattern (the caller then keeps the slots as they are).
({List<String> slots, bool asNeeded})? slotsFromFrequency(String text) {
  final t = text.toLowerCase().replaceAll(RegExp(r'[().,]'), ' ').trim();
  if (t.isEmpty) return null;
  if (RegExp(r'\b(sos|prn|when needed|if needed|as needed)\b').hasMatch(t)) {
    return (slots: <String>[], asNeeded: true);
  }
  const n = r'([0-9½¼¾]+(?:\.5)?)';
  final m = RegExp(
    '(?<![0-9½¼¾.])$n\\s*-\\s*$n\\s*-\\s*$n(?:\\s*-\\s*$n)?(?![0-9½¼¾-])',
  ).firstMatch(text.replaceAll('–', '-').replaceAll('—', '-'));
  if (m != null) {
    final counts = [
      for (var i = 1; i <= 4; i++)
        if (m.group(i) != null) m.group(i)!,
    ];
    final order = counts.length == 3
        ? ['morning', 'afternoon', 'night']
        : ['morning', 'afternoon', 'evening', 'night'];
    return (
      slots: [
        for (var i = 0; i < counts.length; i++)
          if (counts[i].trim() != '0' && counts[i].trim().isNotEmpty) order[i],
      ],
      asNeeded: false,
    );
  }
  for (final w in RegExp(r'[a-z]+').allMatches(t).map((x) => x.group(0)!)) {
    if ((w == 'od' || w == 'qd' || w == 'daily') && !t.contains('twice')) {
      return (slots: ['morning'], asNeeded: false);
    }
    if (w == 'bd' || w == 'bid') {
      return (slots: ['morning', 'night'], asNeeded: false);
    }
    if (w == 'tds' || w == 'tid') {
      return (slots: ['morning', 'afternoon', 'night'], asNeeded: false);
    }
    if (w == 'qid') {
      return (
        slots: ['morning', 'afternoon', 'evening', 'night'],
        asNeeded: false,
      );
    }
    if (w == 'hs') return (slots: ['night'], asNeeded: false);
  }
  if (t.contains('twice')) {
    return (slots: ['morning', 'night'], asNeeded: false);
  }
  if (t.contains('thrice') || t.contains('three times')) {
    return (slots: ['morning', 'afternoon', 'night'], asNeeded: false);
  }
  return null;
}

/// MIME type from the first bytes of a picture (the picker does not always report one).
String sniffImageMime(Uint8List b) {
  if (b.length > 4 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return 'image/png';
  }
  if (b.length >= 12 &&
      String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }
  return 'image/jpeg';
}

/// Why a reading may be wrong, in words for the user.
String legibilityLabel(String legibility) => switch (legibility) {
  'clear' => 'Picture is clear',
  'poor' => 'Hard to read: check everything',
  _ => 'Partly unclear: check carefully',
};
