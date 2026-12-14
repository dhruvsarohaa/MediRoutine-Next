import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_service.dart';

/// Family sync on Cloud Firestore with anonymous sign-in (packages verified on pub.dev:
/// firebase_core 5.1, cloud_firestore 7.1, firebase_auth 7.0).
///
/// Layout: `families/{CODE}` holds the member uids; `families/{CODE}/{collection}/{id}` holds one
/// record each. `firestore.rules` lets only the uids listed in the family read or write them.
/// Firestore's listeners push a change to the other phone as soon as the server has it, and it keeps
/// a local copy, so changes made offline are sent when the phone reconnects.
class FirestoreSyncService extends SyncService {
  FirestoreSyncService(
    this._prefs, {
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  static const _kCode = 'mr_familyCode';

  final SharedPreferences _prefs;
  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  String? _code;
  bool _settingUp = false;
  bool _disposed = false;
  int _generation = 0;

  void _beginSetup() {
    if (_settingUp || _code != null) {
      throw const SyncException('Family setup is already in progress.');
    }
    _settingUp = true;
  }

  SyncState _state = SyncState.off;
  String? _error;
  void Function(RemoteChange change)? _onRemote;
  final _subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _configSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _vaultSub;
  String? _vaultVersion;
  @override
  String? get vaultVersion => _vaultVersion;
  String? _backendUrl;
  @override
  String? get backendUrl => _backendUrl;

  /// JSON last known to be in the cloud for each record (what this phone sent or applied).
  final _known = <String, Map<String, String>>{};
  final _initialDone = <String>{};
  final _serverRecords = <String, Map<String, (String, Object?)>>{};

  /// Collections whose latest snapshot came from the phone's cache, not the server.
  final _fromCache = <String>{};

  @override
  SyncState get state => _state;
  @override
  String? get familyCode => _code;
  @override
  String? get lastError => _error;
  DateTime? _lastReceived;
  @override
  DateTime? get lastReceived => _lastReceived;

  void _set(SyncState s, [String? error]) {
    if (_disposed) return;
    _state = s;
    _error = error;
    notifyListeners();
  }

  DocumentReference<Map<String, dynamic>> get _family =>
      _db.collection('families').doc(_code);

  Future<String> _uid() async {
    final user = _auth.currentUser ?? (await _auth.signInAnonymously()).user;
    return user!.uid;
  }

  @override
  Future<void> start({
    required void Function(RemoteChange change) onRemote,
  }) async {
    _onRemote = onRemote;
    final saved = _prefs.getString(_kCode);
    if (saved == null) return;
    _code = saved;
    // Seed the diff from the local store, including data from older app builds.
    // A server-confirmed first snapshot can then remove records deleted while closed.
    for (final entry in syncedCollections.entries) {
      final key = entry.key == familyClinicBookingsKey
          ? familyClinicBookingsCacheKey(saved)
          : entry.key;
      final raw = _prefs.getString(key);
      if (raw == null) continue;
      Object? rows;
      try {
        rows = jsonDecode(raw);
      } on FormatException {
        continue;
      }
      if (rows is! List) continue;
      _known[entry.value] = {
        for (final row in rows.whereType<Map<String, dynamic>>())
          if (row['id'] is String) row['id'] as String: jsonEncode(row),
      };
    }
    _set(SyncState.connecting);
    try {
      await _uid();
      if (_code == saved && !_disposed) _listen();
    } on Object catch (e) {
      _set(SyncState.offline, _explain(e));
    }
  }

  @override
  Future<String> createFamily(
    Map<String, List<Map<String, dynamic>>> data,
  ) async {
    _beginSetup();
    DocumentReference<Map<String, dynamic>>? created;
    try {
      final uid = await _uid();
      final ref = await _db.runTransaction((tx) async {
        final candidate = _db.collection('families').doc(generateFamilyCode());
        if ((await tx.get(candidate)).exists) {
          throw const SyncException('Please try again.');
        }
        tx.set(candidate, {
          'members': [uid],
          'createdAt': FieldValue.serverTimestamp(),
        });
        return candidate;
      });
      created = ref;
      var batch = _db.batch();
      var count = 0;
      for (final entry in data.entries) {
        final known = _known[entry.key] = {};
        for (final row in entry.value) {
          final id = row['id'] as String;
          batch.set(ref.collection(entry.key).doc(id), {
            ...row,
            '_updatedAt': FieldValue.serverTimestamp(),
          });
          known[id] = jsonEncode(row);
          if (++count == 400) {
            await batch.commit();
            batch = _db.batch();
            count = 0;
          }
        }
      }
      if (count > 0) await batch.commit();
      await _activate(ref.id);
      return ref.id;
    } on Object catch (e) {
      _known.clear();
      if (created != null) await _withdraw(created);
      throw SyncException(_explain(e));
    } finally {
      _settingUp = false;
    }
  }

  Future<void> _activate(String code) async {
    await _prefs.setString(_kCode, code);
    _code = code;
    _set(SyncState.connecting);
    _listen();
  }

  Future<void> _withdraw(DocumentReference<Map<String, dynamic>> ref) async {
    final uid = await _uid();
    // A transaction fails promptly offline and leaves the local membership intact.
    await _db.runTransaction((tx) async {
      final doc = await tx.get(ref);
      final members = doc.data()?['members'] as List?;
      if (members != null && members.contains(uid)) {
        tx.update(ref, {
          'members': FieldValue.arrayRemove([uid]),
        });
      }
    });
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> joinFamily(
    String code,
  ) async {
    final normalized = normalizeFamilyCode(code);
    if (normalized == null) {
      throw const SyncException(
        'That is not a valid code. It has 8 letters and numbers.',
      );
    }
    _beginSetup();
    final ref = _db.collection('families').doc(normalized);
    var added = false;
    try {
      final uid = await _uid();
      added = await _db.runTransaction((tx) async {
        final doc = await tx.get(ref);
        final members = doc.data()?['members'] as List?;
        if (members == null || members.isEmpty) {
          throw const SyncException('No family found with that code.');
        }
        if (members.contains(uid)) return false;
        tx.update(ref, {
          'members': FieldValue.arrayUnion([uid]),
        });
        return true;
      });
      final out = <String, List<Map<String, dynamic>>>{};
      for (final name in syncedCollections.values) {
        final snap = await ref
            .collection(name)
            .get(const GetOptions(source: Source.server));
        out[name] = [for (final d in snap.docs) _clean(d.data())];
        _known[name] = {
          for (final d in snap.docs) d.id: jsonEncode(_clean(d.data())),
        };
      }
      await _activate(normalized);
      return out;
    } on Object catch (e) {
      _known.clear();
      if (added) await _withdraw(ref);
      throw SyncException(_explain(e));
    } finally {
      _settingUp = false;
    }
  }

  @override
  Future<void> leaveFamily() async {
    if (_code == null) return;
    try {
      await _withdraw(_family);
    } on Object catch (e) {
      throw SyncException(_explain(e));
    }
    await _stop();
    _backendUrl = null;
    _vaultVersion = null;
    _lastReceived = null;
    _code = null;
    _known.clear();
    await _prefs.remove(_kCode);
    _set(SyncState.off);
  }

  Future<void> _stop() async {
    ++_generation;
    final cancellations = [
      for (final sub in _subs) sub.cancel(),
      if (_configSub != null) _configSub!.cancel(),
      if (_vaultSub != null) _vaultSub!.cancel(),
    ];
    _subs.clear();
    _configSub = null;
    _vaultSub = null;
    _initialDone.clear();
    _serverRecords.clear();
    _fromCache.clear();
    await Future.wait(cancellations);
  }

  void _listen() {
    if (_disposed) return;
    final generation = ++_generation;
    // The laptop's tunnel writes its current https address here (tools/backend_tunnel.py).
    _configSub = _family.collection('config').doc('backend').snapshots().listen(
      (doc) {
        if (generation != _generation) return;
        final url = doc.data()?['url'];
        final next = url is String && url.startsWith('https://') ? url : null;
        if (next == _backendUrl) return;
        _backendUrl = next;
        notifyListeners();
      },
      onError: (Object _) {},
    );
    _vaultSub = _family.collection('config').doc('vault').snapshots().listen((
      doc,
    ) {
      if (generation != _generation) return;
      final value = doc.data()?['revision'];
      final revision = value is String ? value : null;
      if (revision == _vaultVersion) return;
      _vaultVersion = revision;
      notifyListeners();
    }, onError: (Object _) {});
    for (final name in syncedCollections.values) {
      _subs.add(
        _family
            .collection(name)
            // Metadata changes tell us when the server is (un)reachable: Firestore retries a lost
            // connection silently, so without them the app would keep saying "Live" while offline.
            .snapshots(includeMetadataChanges: true)
            .listen(
              (snap) {
                if (generation == _generation) _onSnapshot(name, snap);
              },
              onError: (Object e) {
                if (generation == _generation) {
                  _fromCache.add(name);
                  _set(SyncState.offline, _explain(e));
                }
              },
            ),
      );
    }
  }

  @override
  void signalVaultChange(String family) {
    if (_disposed || _code != family) return;
    unawaited(
      _family
          .collection('config')
          .doc('vault')
          .set({'revision': generateFamilyCode()})
          .catchError((Object _) {
            // The record is already saved in the Vault. A refresh can still find it.
          }),
    );
  }

  void _onSnapshot(String name, QuerySnapshot<Map<String, dynamic>> snap) {
    if (snap.metadata.isFromCache) {
      _fromCache.add(name);
    } else {
      _fromCache.remove(name);
    }
    final initial = !_initialDone.contains(name);
    final confirmed =
        !snap.metadata.isFromCache && !snap.metadata.hasPendingWrites;
    if (confirmed) _initialDone.add(name);
    final next = _fromCache.isNotEmpty
        ? SyncState.offline
        : _initialDone.length == syncedCollections.length
        ? SyncState.live
        : SyncState.connecting;
    if (_state != next) _set(next);
    // The local store already contains cached and pending writes.
    if (!confirmed) return;
    final known = _known.putIfAbsent(name, () => {});
    final server = _serverRecords.putIfAbsent(name, () => {});
    final upserts = <Map<String, dynamic>>[];
    final ids = <String>{};
    for (final doc in snap.docs) {
      ids.add(doc.id);
      final raw = doc.data();
      final data = _clean(raw);
      final json = jsonEncode(data);
      // A queued refill can bring stock back to the last confirmed count.
      final version = (json, name == 'medicines' ? raw['_updatedAt'] : null);
      final changed = server[doc.id] != version;
      server[doc.id] = version;
      if (changed && known[doc.id] != json) {
        known[doc.id] = json;
        upserts.add(data);
      }
    }
    final removed = known.keys.where((id) => !ids.contains(id)).toList();
    server.removeWhere((id, _) => !ids.contains(id));
    for (final id in removed) {
      known.remove(id);
    }
    if (upserts.isEmpty && removed.isEmpty) return;
    if (!initial) _lastReceived = DateTime.now();
    _onRemote?.call(
      RemoteChange(
        collection: name,
        upserts: upserts,
        removedIds: removed,
        initial: initial,
      ),
    );
  }

  /// Drops the server-only fields so the record is the same JSON the app saves.
  Map<String, dynamic> _clean(Map<String, dynamic> data) =>
      Map.of(data)..remove('_updatedAt');

  @override
  void push(
    String collection,
    List<Map<String, dynamic>> records, {
    bool removeMissing = true,
    MedicineRefill? refill,
  }) {
    if (_code == null) return;
    final known = _known.putIfAbsent(collection, () => {});
    final col = _family.collection(collection);
    final ids = <String>{};
    for (final r in records) {
      final id = r['id'] as String;
      ids.add(id);
      final json = jsonEncode(r);
      if (known[id] == json) continue;
      final before = known[id];
      known[id] = json;
      final doc = col.doc(id);
      final write = collection == 'medicines' && before != null
          ? doc.update(
              _medicineUpdates(
                jsonDecode(before) as Map<String, dynamic>,
                r,
                refill?.id == id ? refill?.amount : null,
              ),
            )
          : doc.set({...r, '_updatedAt': FieldValue.serverTimestamp()});
      unawaited(
        _guard(
          write,
          rollback: () {
            if (known[id] != json) return;
            if (before == null) {
              known.remove(id);
            } else {
              known[id] = before;
            }
          },
        ),
      );
    }
    if (!removeMissing) return;
    for (final id in known.keys.toList()) {
      if (ids.contains(id)) continue;
      _delete(collection, id, known);
    }
  }

  Map<String, dynamic> _medicineUpdates(
    Map<String, dynamic> before,
    Map<String, dynamic> current,
    int? refillAmount,
  ) {
    return {
      for (final entry in current.entries)
        if (entry.value != before[entry.key] || !before.containsKey(entry.key))
          entry.key: entry.value,
      for (final key in before.keys)
        if (!current.containsKey(key)) key: FieldValue.delete(),
      // Independent refills accumulate even from the same original count.
      if (refillAmount != null)
        'stockCount': FieldValue.increment(refillAmount),
      '_updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// A failed write (no network is not a failure: Firestore keeps it and retries) is shown to the user.
  Future<void> _guard(
    Future<void> write, {
    required void Function() rollback,
  }) async {
    final generation = _generation;
    try {
      await write;
    } on Object catch (e) {
      if (generation != _generation) return;
      rollback();
      _set(SyncState.offline, _explain(e));
    }
  }

  @override
  void remove(String collection, Iterable<String> ids) {
    if (_code == null) return;
    final known = _known.putIfAbsent(collection, () => {});
    for (final id in ids) {
      _delete(collection, id, known);
    }
  }

  void _delete(String collection, String id, Map<String, String> known) {
    final previous = known.remove(id);
    unawaited(
      _guard(
        _family.collection(collection).doc(id).delete(),
        rollback: () {
          if (previous != null) known.putIfAbsent(id, () => previous);
        },
      ),
    );
  }

  @override
  void acknowledge(String collection, Map<String, String> jsonById) {
    _known.putIfAbsent(collection, () => {}).addAll(jsonById);
  }

  String _explain(Object e) {
    if (e is SyncException) return e.message;
    if (e is FirebaseException) {
      switch (e.code) {
        case 'permission-denied':
          return 'Not allowed. Check the family code, or that sync rules are published.';
        case 'unavailable':
          return 'No connection to the cloud. Changes are kept and sent when you are back online.';
        case 'not-found':
          return 'The cloud database is not set up yet.';
      }
    }
    return 'Sync problem: $e';
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_stop());
    super.dispose();
  }
}
