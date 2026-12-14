import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../core/util/dates.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// `enum MedicineForm` (Models.swift:51-69). `value` is the Swift rawValue.
enum MedicineForm {
  tablet('tablet', Icons.medication),
  capsule('capsule', Icons.medication_outlined),
  syrup('syrup', Icons.local_drink),
  injection('injection', Icons.vaccines),
  drops('drops', Icons.water_drop),
  inhaler('inhaler', Icons.air);

  const MedicineForm(this.value, this.icon);

  final String value;

  /// Nearest Material icon to the SF Symbol in Swift (no exact parity, see 02_swift_inventory.md §2).
  final IconData icon;

  static MedicineForm fromValue(Object? v) => MedicineForm.values.firstWhere(
    (e) => e.value == v,
    orElse: () => MedicineForm.tablet,
  );
}

/// `enum MealTiming` (Models.swift:72-79).
enum MealTiming {
  afterFood('After food'),
  beforeFood('Before food'),
  withFood('With food'),
  emptyStomach('Empty stomach'),
  beforeSleep('Before sleep'),
  anytime('Anytime');

  const MealTiming(this.value);

  final String value;

  static MealTiming fromValue(Object? v) => MealTiming.values.firstWhere(
    (e) => e.value == v,
    orElse: () => MealTiming.afterFood,
  );
}

/// `struct Medicine` (Models.swift:82-136).
class Medicine {
  Medicine({
    String? id,
    required this.name,
    required this.dosage,
    this.form = MedicineForm.tablet,
    this.quantityPerDose = 1,
    this.timing = MealTiming.afterFood,
    this.assignedMemberId,
    this.assignedMemberName = 'Ayush',
    this.stockCount = 30,
    this.refillThreshold = 5,
    this.notes = '',
    this.colorHex = 'E53950',
    DateTime? expiryDate,
    this.batchNumber = 'MR-8204',
    this.isDemo = false,
    this.instructions = 'Take with a glass of water after meals',
  }) : id = id ?? newId(),
       expiryDate = expiryDate ?? addMonths(DateTime.now(), 6);

  final String id;
  String name;
  String dosage;
  MedicineForm form;
  int quantityPerDose;
  MealTiming timing;
  String? assignedMemberId;
  String assignedMemberName;
  int stockCount;
  int refillThreshold;
  String notes;
  String colorHex;
  DateTime expiryDate;
  String batchNumber;
  final bool isDemo;
  String instructions;

  String get doseDescription =>
      '$quantityPerDose ${form.value} • ${timing.value}';

  bool get isLowStock => stockCount <= refillThreshold;

  int daysUntilExpiry([DateTime? now]) =>
      calendarDaysBetween(now ?? DateTime.now(), expiryDate);

  bool isExpired([DateTime? now]) => daysUntilExpiry(now) <= 0;

  bool isExpiringSoon([DateTime? now]) {
    final days = daysUntilExpiry(now);
    return days > 0 && days <= 30;
  }

  String expiryStatusString([DateTime? now]) {
    final days = daysUntilExpiry(now);
    if (isExpired(now)) return 'Expired ${days.abs()} days ago';
    if (days <= 7) return 'Expires in $days days!';
    if (days <= 30) return 'Expires in $days days';
    return 'Exp: ${DateFormat('MMM yyyy').format(expiryDate)}';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'dosage': dosage,
    'form': form.value,
    'quantityPerDose': quantityPerDose,
    'timing': timing.value,
    'assignedMemberId': assignedMemberId,
    'assignedMemberName': assignedMemberName,
    'stockCount': stockCount,
    'refillThreshold': refillThreshold,
    'notes': notes,
    'colorHex': colorHex,
    'expiryDate': expiryDate.toIso8601String(),
    'batchNumber': batchNumber,
    if (isDemo) 'isDemo': true,
    'instructions': instructions,
  };

  factory Medicine.fromJson(Map<String, dynamic> j) => Medicine(
    id: j['id'] as String,
    name: j['name'] as String,
    dosage: j['dosage'] as String,
    form: MedicineForm.fromValue(j['form']),
    quantityPerDose: j['quantityPerDose'] as int,
    timing: MealTiming.fromValue(j['timing']),
    assignedMemberId: j['assignedMemberId'] as String?,
    assignedMemberName: j['assignedMemberName'] as String,
    stockCount: j['stockCount'] as int,
    refillThreshold: j['refillThreshold'] as int,
    notes: j['notes'] as String,
    colorHex: j['colorHex'] as String,
    expiryDate: parseDate(j['expiryDate']),
    batchNumber: j['batchNumber'] as String,
    isDemo:
        j['isDemo'] == true ||
        const {
          ('Paracetamol', '500 mg', 'PCM-9421'),
          ('Vitamin D3', '1000 IU', 'VTD-2201'),
          ('Atorvastatin', '10 mg', 'ATV-8820'),
          ('Metformin', '500 mg', 'MTF-1104'),
        }.contains((j['name'], j['dosage'], j['batchNumber'])),
    instructions: j['instructions'] as String,
  );
}
