import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/models/family_member.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('family CRUD persists, including an empty collection', () async {
    SharedPreferences.setMockInitialValues({AppStore.kFamily: '[]'});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs)..load();
    store.addFamilyMember(
      name: 'A',
      relation: 'Mother',
      age: 45,
      condition: 'General',
      phone: '123',
    );
    final member = store.familyMembers.single;
    store.updateFamilyMember(
      FamilyMember(
        id: member.id,
        name: 'B',
        relation: member.relation,
        age: member.age,
        primaryCondition: member.primaryCondition,
        phoneNumber: member.phoneNumber,
      ),
    );
    expect((AppStore(prefs)..load()).familyMembers.single.name, 'B');
    store.deleteFamilyMember(member.id);
    expect((AppStore(prefs)..load()).familyMembers, isEmpty);
  });

  test(
    'only a first contact is primary; deletion does not promote another',
    () async {
      SharedPreferences.setMockInitialValues({AppStore.kContacts: '[]'});
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs)..load();
      store.addEmergencyContact(name: 'A', relationship: 'Mother', phone: '1');
      store.addEmergencyContact(name: 'B', relationship: 'Father', phone: '2');
      expect(store.emergencyContacts.map((c) => c.isPrimary), [true, false]);
      store.deleteEmergencyContact(store.emergencyContacts.first.id);
      expect(
        (AppStore(prefs)..load()).emergencyContacts.single.isPrimary,
        isFalse,
      );
    },
  );
}
