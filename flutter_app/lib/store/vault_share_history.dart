import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

typedef ActiveVaultShare = ({
  String code,
  String origin,
  String? owner,
  String patient,
  String? family,
  DateTime expires,
});

/// Owner-scoped references to links published from this installation.
class VaultShareHistory {
  VaultShareHistory(this._prefs);

  final SharedPreferences _prefs;
  static const _key = 'mr_activeVaultShares';
  static final _code = RegExp(r'^[A-Za-z0-9_-]{32}$');

  List<ActiveVaultShare> _active(DateTime now) {
    final shares = <ActiveVaultShare>[];
    for (final row in _prefs.getStringList(_key) ?? const <String>[]) {
      try {
        final data = jsonDecode(row);
        if (data is! Map<String, dynamic>) continue;
        final code = data['code'];
        final origin = data['origin'];
        final owner = data['owner'];
        final patient = data['patient'];
        final family = data['family'];
        final expiry = data['expires'];
        if (code is! String ||
            !_code.hasMatch(code) ||
            origin is! String ||
            patient is! String ||
            (owner != null && owner is! String) ||
            (family != null && family is! String) ||
            expiry is! int) {
          continue;
        }
        final expires = DateTime.fromMillisecondsSinceEpoch(expiry);
        if (expires.isAfter(now)) {
          shares.add((
            code: code,
            origin: origin,
            owner: owner as String?,
            patient: patient,
            family: family as String?,
            expires: expires,
          ));
        }
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    return shares;
  }

  Future<List<ActiveVaultShare>> forAccount({
    required String origin,
    required String? owner,
    required DateTime now,
  }) async {
    final active = _active(now);
    if ((_prefs.getStringList(_key)?.length ?? 0) != active.length) {
      await _write(active);
    }
    return active
        .where((share) => share.origin == origin && share.owner == owner)
        .toList();
  }

  Future<void> remember(ActiveVaultShare share, DateTime now) => _write([
    share,
    for (final active in _active(now))
      if (active.origin != share.origin || active.code != share.code) active,
  ]);

  Future<void> forget(ActiveVaultShare share, DateTime now) => _write([
    for (final active in _active(now))
      if (active.origin != share.origin || active.code != share.code) active,
  ]);

  Future<void> _write(List<ActiveVaultShare> shares) async {
    final saved = await _prefs.setStringList(_key, [
      for (final share in shares)
        jsonEncode({
          'code': share.code,
          'origin': share.origin,
          'owner': share.owner,
          'patient': share.patient,
          'family': share.family,
          'expires': share.expires.millisecondsSinceEpoch,
        }),
    ]);
    if (!saved) throw StateError('Could not save QR share history.');
  }
}
