import 'medicine.dart';

/// `struct EmergencyContact` (Models.swift:493-499).
class EmergencyContact {
  EmergencyContact({
    String? id,
    required this.name,
    required this.relationship,
    required this.phone,
    this.isPrimary = false,
  }) : id = id ?? newId();

  final String id;
  String name;
  String relationship;
  String phone;
  bool isPrimary;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'relationship': relationship,
    'phone': phone,
    'isPrimary': isPrimary,
  };

  factory EmergencyContact.fromJson(Map<String, dynamic> j) => EmergencyContact(
    id: j['id'] as String,
    name: j['name'] as String,
    relationship: j['relationship'] as String,
    phone: j['phone'] as String,
    isPrimary: j['isPrimary'] as bool,
  );
}
