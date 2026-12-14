import 'dart:math';

import 'package:flutter/foundation.dart';

const clinicBookingsCollection = 'clinicBookings';
const familyClinicBookingsKey = 'mr_familyClinicBookings';

String familyClinicBookingsCacheKey(String code) =>
    '${familyClinicBookingsKey}_$code';

/// Collections that are shared inside a family: the store key each one is saved under, and its name
/// in the cloud. Documents are the same JSON the app already saves on the phone.
const syncedCollections = <String, String>{
  'mr_medicines': 'medicines',
  'mr_todaySchedule': 'schedule',
  'mr_familyMembers': 'family',
  'mr_emergencyContacts': 'contacts',
  'mr_dietPlans': 'diet',
  familyClinicBookingsKey: clinicBookingsCollection,
};

enum SyncState {
  /// Not in a family (or sync is not available on this platform).
  off,

  /// Signing in / opening the family.
  connecting,

  /// Listening; changes flow both ways.
  live,

  /// The family is set up but the cloud cannot be reached right now; changes are kept and sent later.
  offline,
}

enum FamilySyncEntry { view, create, join, leave }

typedef MedicineRefill = ({String id, int amount});

/// Records of one collection that changed in the cloud.
class RemoteChange {
  const RemoteChange({
    required this.collection,
    required this.upserts,
    required this.removedIds,
    this.initial = false,
  });

  /// Cloud name (`medicines`, `schedule`, ...).
  final String collection;
  final List<Map<String, dynamic>> upserts;
  final List<String> removedIds;

  /// True for the first snapshot after listening started (the existing state, not a new event).
  final bool initial;
}

class SyncException implements Exception {
  const SyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Family sync, behind an interface so the store can be tested without a network.
abstract class SyncService extends ChangeNotifier {
  SyncState get state;

  /// The family invite code (`ABCD-EFGH`), or null when not in a family.
  String? get familyCode;

  /// Last problem to show the user (null when fine).
  String? get lastError;

  /// Backend address published to the family by the laptop's tunnel (null: none published).
  String? get backendUrl => null;

  /// Only the revision syncs here. Shared medical records live in the Vault.
  String? get vaultVersion => null;
  void signalVaultChange(String family) {}

  /// When a change from another phone last arrived (null: none yet since the app started).
  DateTime? get lastReceived => null;

  /// Restores a family joined earlier and starts listening. [onRemote] receives changes made on other
  /// phones.
  Future<void> start({required void Function(RemoteChange change) onRemote});

  /// Creates a family, uploads [data] (keyed by cloud collection name) and returns the invite code.
  Future<String> createFamily(Map<String, List<Map<String, dynamic>>> data);

  /// Joins the family with [code]; returns that family's records (keyed by collection) so the phone can
  /// replace its own with them.
  Future<Map<String, List<Map<String, dynamic>>>> joinFamily(String code);

  Future<void> leaveFamily();

  /// Sends changed records. Use [removeMissing] only when [records] contains the entire collection.
  /// Pass [refill] when an explicit stock receipt increased one existing medicine's count.
  void push(
    String collection,
    List<Map<String, dynamic>> records, {
    bool removeMissing = true,
    MedicineRefill? refill,
  });

  /// Tells the service which JSON the phone now holds for records it just applied from the cloud, so
  /// they are not sent back.
  void acknowledge(String collection, Map<String, String> jsonById);

  /// Deletes these records from the family in the cloud, whether or not this phone has seen them
  /// there yet.
  void remove(String collection, Iterable<String> ids) {}
}

/// Sync that is not available (tests, web, no Firebase).
class NoopSyncService extends SyncService {
  @override
  SyncState get state => SyncState.off;
  @override
  String? get familyCode => null;
  @override
  String? get lastError => null;
  @override
  Future<void> start({
    required void Function(RemoteChange change) onRemote,
  }) async {}
  @override
  Future<String> createFamily(Map<String, List<Map<String, dynamic>>> data) =>
      throw const SyncException('Family sync is not available on this device.');
  @override
  Future<Map<String, List<Map<String, dynamic>>>> joinFamily(String code) =>
      throw const SyncException('Family sync is not available on this device.');
  @override
  Future<void> leaveFamily() async {}
  @override
  void push(
    String collection,
    List<Map<String, dynamic>> records, {
    bool removeMissing = true,
    MedicineRefill? refill,
  }) {}
  @override
  void acknowledge(String collection, Map<String, String> jsonById) {}
}

const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// A new 8-character invite code (no 0/O/1/I), from a secure random source.
String generateFamilyCode([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(
    8,
    (_) => _codeAlphabet[r.nextInt(_codeAlphabet.length)],
  ).join();
}

/// Upper-cases, drops spaces and dashes; null when the text is not a valid code.
String? normalizeFamilyCode(String input) {
  final c = input.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (c.length != 8) return null;
  if (c.split('').any((ch) => !_codeAlphabet.contains(ch))) return null;
  return c;
}

/// `ABCD-EFGH` for display.
String formatFamilyCode(String code) =>
    '${code.substring(0, 4)}-${code.substring(4)}';
