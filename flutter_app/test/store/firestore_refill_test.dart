import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/sync/firestore_sync_service.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'refills from stale devices add stock without overwriting medicine details',
    () async {
      final expiry = DateTime(2027, 6, 1);
      final medicine = Medicine(
        id: 'elder-medicine',
        name: 'Fixture tablet',
        dosage: '10 mg',
        assignedMemberId: 'elder',
        stockCount: 4,
        expiryDate: expiry,
      );
      final sibling = Medicine.fromJson({
        ...medicine.toJson(),
        'id': 'sibling-medicine',
        'assignedMemberId': 'sibling',
        'stockCount': 11,
      });
      final database = _Database();
      addTearDown(database.medicineSnapshots.close);
      Future<AppStore> phone() async {
        SharedPreferences.setMockInitialValues({
          'mr_familyCode': 'QAAB2345',
          AppStore.kMedicines: jsonEncode([
            medicine.toJson(),
            sibling.toJson(),
          ]),
          AppStore.kSchedule: '[]',
        });
        final preferences = await SharedPreferences.getInstance();
        final service = FirestoreSyncService(
          preferences,
          firestore: database,
          auth: _Auth(),
        );
        final store = AppStore(preferences)..load();
        await store.attachSync(service);
        addTearDown(service.dispose);
        return store;
      }

      final first = await phone();
      final second = await phone();
      first.refillMedicine(medicine.id, amount: 7, renewExpiringBatch: false);
      second.refillMedicine(medicine.id, amount: 10, renewExpiringBatch: false);

      expect(first.medicineById(medicine.id)?.stockCount, 11);
      expect(second.medicineById(medicine.id)?.stockCount, 14);
      expect(second.medicineById(medicine.id)?.expiryDate, expiry);
      expect(second.medicineById(sibling.id)?.stockCount, 11);
      const path = 'families/QAAB2345/medicines/elder-medicine';
      expect(database.updates.map((write) => write.$1), [path, path]);
      expect(database.updates.map((write) => write.$2), [
        {
          'stockCount': FieldValue.increment(7),
          '_updatedAt': FieldValue.serverTimestamp(),
        },
        {
          'stockCount': FieldValue.increment(10),
          '_updatedAt': FieldValue.serverTimestamp(),
        },
      ]);

      first.medicineById(medicine.id)!.notes = 'Updated notes';
      first.sync.push('medicines', [
        for (final med in first.medicines) med.toJson(),
      ]);
      expect(database.updates.last.$2, {
        'notes': 'Updated notes',
        '_updatedAt': FieldValue.serverTimestamp(),
      });

      second.medicineById(medicine.id)!.stockCount = 15;
      second.sync.push('medicines', [
        for (final med in second.medicines) med.toJson(),
      ]);
      expect(database.updates.last.$2['stockCount'], 15);
    },
  );

  test('a confirmed refill can return to the last seen stock', () async {
    final medicine = Medicine(
      id: 'elder-medicine',
      name: 'Fixture tablet',
      dosage: '10 mg',
      assignedMemberId: 'elder',
      stockCount: 10,
      expiryDate: DateTime(2027, 6, 1),
    );
    final sibling = Medicine.fromJson({
      ...medicine.toJson(),
      'id': 'sibling-medicine',
      'assignedMemberId': 'sibling',
      'stockCount': 11,
    });
    final records = [medicine.toJson(), sibling.toJson()];
    SharedPreferences.setMockInitialValues({
      'mr_familyCode': 'QAAB2345',
      AppStore.kMedicines: jsonEncode(records),
      AppStore.kSchedule: '[]',
    });
    final preferences = await SharedPreferences.getInstance();
    final database = _Database();
    addTearDown(database.medicineSnapshots.close);
    final service = FirestoreSyncService(
      preferences,
      firestore: database,
      auth: _Auth(),
    );
    addTearDown(service.dispose);
    final store = AppStore(preferences)..load();
    await store.attachSync(service);

    final firstRevision = Timestamp(1, 0);
    final oldStock = {...records.first, '_updatedAt': firstRevision};
    final otherMember = {...records.last, '_updatedAt': firstRevision};
    database.medicineSnapshots.add(_MedicineSnapshot([oldStock, otherMember]));

    store.refillMedicine(medicine.id, amount: 7, renewExpiringBatch: false);
    database.medicineSnapshots.add(
      _MedicineSnapshot([oldStock, otherMember], fromCache: true),
    );
    database.medicineSnapshots.add(
      _MedicineSnapshot([
        {...oldStock, 'stockCount': 17, '_updatedAt': Timestamp(2, 0)},
        otherMember,
      ], pendingWrites: true),
    );
    expect(store.medicineById(medicine.id)?.stockCount, 17);

    // Device B recorded a lower count before A's queued refill reached Firestore.
    database.medicineSnapshots.add(
      _MedicineSnapshot([
        {...oldStock, '_updatedAt': Timestamp(3, 0)},
        otherMember,
      ]),
    );
    expect(store.medicineById(medicine.id)?.stockCount, 10);
    expect(store.medicineById(sibling.id)?.stockCount, 11);
    expect(store.medicineById(medicine.id)?.expiryDate, medicine.expiryDate);
    expect(database.updates, hasLength(1));
    final saved =
        jsonDecode(preferences.getString(AppStore.kMedicines)!) as List;
    expect(saved.first['stockCount'], 10);
  });
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  User get currentUser => _User();
}

class _User extends Fake implements User {
  @override
  String get uid => 'fixture';
}

class _Database extends Fake implements FirebaseFirestore {
  final updates = <(String, Map<Object, Object?>)>[];
  final medicineSnapshots =
      StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast(
        sync: true,
      );

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path);
}

class _MedicineSnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _MedicineSnapshot(
    List<Map<String, dynamic>> rows, {
    bool fromCache = false,
    bool pendingWrites = false,
  }) : docs = rows.map(_MedicineDocument.new).toList(),
       metadata = _SnapshotMetadata(fromCache, pendingWrites);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  final SnapshotMetadata metadata;
}

// ignore: subtype_of_sealed_class
class _MedicineDocument extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _MedicineDocument(this.record);
  final Map<String, dynamic> record;
  @override
  String get id => record['id'] as String;
  @override
  Map<String, dynamic> data() => record;
}

class _SnapshotMetadata extends Fake implements SnapshotMetadata {
  _SnapshotMetadata(this.isFromCache, this.hasPendingWrites);
  @override
  final bool isFromCache;
  @override
  final bool hasPendingWrites;
}

// Capture the public SDK calls without opening a Firebase connection.
// ignore: subtype_of_sealed_class
class _Collection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.database, this.path);
  final _Database database;
  @override
  final String path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Document(database, '${this.path}/$path');

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => path.endsWith('/medicines')
      ? database.medicineSnapshots.stream
      : const Stream.empty();
}

// ignore: subtype_of_sealed_class
class _Document extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _Document(this.database, this.path);
  final _Database database;
  @override
  final String path;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _Collection(database, '$path/$collectionPath');

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => const Stream.empty();

  @override
  Future<void> update(Map<Object, Object?> data) async =>
      database.updates.add((path, data));
}
