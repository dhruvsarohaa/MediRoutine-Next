import 'dart:convert';
import 'dart:math';

import 'package:mediroutine/core/sync/sync_service.dart';

/// An in-memory "cloud" shared by the [FakeSyncService]s of several phones in a test.
class FakeCloud {
  /// code -> collection -> id -> record JSON.
  final families = <String, Map<String, Map<String, String>>>{};
  final services = <FakeSyncService>[];
  final _random = Random(42);

  String newCode() => generateFamilyCode(_random);
}

class FakeSyncService extends SyncService {
  FakeSyncService(this.cloud) {
    cloud.services.add(this);
  }

  final FakeCloud cloud;
  String? _code;
  SyncState _state = SyncState.off;
  void Function(RemoteChange change)? _onRemote;
  final _known = <String, Map<String, String>>{};

  /// How many records this phone uploaded (to prove applied changes are not sent back).
  int pushed = 0;

  @override
  SyncState get state => _state;
  @override
  String? get familyCode => _code;
  @override
  String? get lastError => null;

  @override
  Future<void> start({
    required void Function(RemoteChange change) onRemote,
  }) async {
    _onRemote = onRemote;
  }

  @override
  Future<String> createFamily(
    Map<String, List<Map<String, dynamic>>> data,
  ) async {
    final code = cloud.newCode();
    cloud.families[code] = {};
    _code = code;
    _state = SyncState.live;
    for (final e in data.entries) {
      push(e.key, e.value);
    }
    notifyListeners();
    return code;
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> joinFamily(
    String code,
  ) async {
    final normalized = code.toUpperCase().replaceAll('-', '').trim();
    final family = cloud.families[normalized];
    if (family == null) {
      throw const SyncException('No family found with that code.');
    }
    _code = normalized;
    _state = SyncState.live;
    final out = {
      for (final name in syncedCollections.values)
        name: [
          for (final json in (family[name] ?? {}).values)
            jsonDecode(json) as Map<String, dynamic>,
        ],
    };
    for (final name in syncedCollections.values) {
      _known[name] = Map.of(family[name] ?? {});
    }
    notifyListeners();
    return out;
  }

  @override
  Future<void> leaveFamily() async {
    _code = null;
    _state = SyncState.off;
    _known.clear();
    notifyListeners();
  }

  @override
  void push(
    String collection,
    List<Map<String, dynamic>> records, {
    bool removeMissing = true,
    MedicineRefill? refill,
  }) {
    final code = _code;
    if (code == null) return;
    final known = _known.putIfAbsent(collection, () => {});
    final stored = cloud.families[code]!.putIfAbsent(collection, () => {});
    final changed = <Map<String, dynamic>>[];
    final ids = <String>{};
    for (final r in records) {
      final id = r['id'] as String;
      ids.add(id);
      final json = jsonEncode(r);
      if (known[id] == json) continue;
      known[id] = json;
      stored[id] = json;
      changed.add(r);
      pushed++;
    }
    final removed = [
      for (final id in known.keys.toList())
        if (removeMissing && !ids.contains(id)) id,
    ];
    for (final id in removed) {
      known.remove(id);
      stored.remove(id);
    }
    if (changed.isEmpty && removed.isEmpty) return;
    for (final other in cloud.services) {
      if (other == this || other._code != code) continue;
      other._deliver(
        RemoteChange(
          collection: collection,
          upserts: changed,
          removedIds: removed,
        ),
      );
    }
  }

  @override
  void remove(String collection, Iterable<String> ids) {
    final code = _code;
    if (code == null) return;
    final list = ids.toList();
    for (final id in list) {
      _known[collection]?.remove(id);
      cloud.families[code]?[collection]?.remove(id);
    }
    for (final other in cloud.services) {
      if (other == this || other._code != code) continue;
      other._deliver(
        RemoteChange(
          collection: collection,
          upserts: const [],
          removedIds: list,
        ),
      );
    }
  }

  void _deliver(RemoteChange change) {
    final known = _known.putIfAbsent(change.collection, () => {});
    for (final r in change.upserts) {
      known[r['id'] as String] = jsonEncode(r);
    }
    for (final id in change.removedIds) {
      known.remove(id);
    }
    _onRemote?.call(change);
  }

  @override
  void acknowledge(String collection, Map<String, String> jsonById) {
    _known.putIfAbsent(collection, () => {}).addAll(jsonById);
  }
}
