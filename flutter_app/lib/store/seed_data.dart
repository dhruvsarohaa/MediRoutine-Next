import '../core/util/dates.dart';
import '../models/app_notification.dart';
import '../models/doctor.dart';
import '../models/emergency_contact.dart';
import '../models/family_member.dart';
import '../models/medicine.dart';
import '../models/scheduled_dose.dart';
import '../models/vital.dart';
import 'seed_doctors.dart';

/// First-launch demo data, ported from `DataStore.loadMockData()` (DataStore.swift:768-1178).
/// Only the collections used so far are included; later slices add theirs.
class SeedData {
  SeedData(DateTime now) {
    final med1 = Medicine(
      name: 'Paracetamol',
      dosage: '500 mg',
      form: MedicineForm.tablet,
      quantityPerDose: 1,
      timing: MealTiming.afterFood,
      assignedMemberName: 'Ayush',
      stockCount: 24,
      refillThreshold: 5,
      expiryDate: now.add(const Duration(days: 7)),
      batchNumber: 'PCM-9421',
      isDemo: true,
      instructions: 'Take 1 tablet after food for body ache',
    );
    final med2 = Medicine(
      name: 'Vitamin D3',
      dosage: '1000 IU',
      form: MedicineForm.capsule,
      quantityPerDose: 1,
      timing: MealTiming.afterFood,
      assignedMemberName: 'Ayush',
      stockCount: 15,
      refillThreshold: 5,
      expiryDate: addMonths(now, 8),
      batchNumber: 'VTD-2201',
      isDemo: true,
      instructions: 'Take with warm milk after breakfast',
    );
    final med3 = Medicine(
      name: 'Atorvastatin',
      dosage: '10 mg',
      form: MedicineForm.tablet,
      quantityPerDose: 1,
      timing: MealTiming.beforeSleep,
      assignedMemberName: 'Ayush',
      stockCount: 18,
      refillThreshold: 5,
      expiryDate: addMonths(now, 14),
      batchNumber: 'ATV-8820',
      isDemo: true,
      instructions: 'Take at bedtime with water',
    );
    final med4 = Medicine(
      name: 'Metformin',
      dosage: '500 mg',
      form: MedicineForm.tablet,
      quantityPerDose: 1,
      timing: MealTiming.afterFood,
      assignedMemberName: 'Rohan',
      stockCount: 4, // Critical stock!
      refillThreshold: 5,
      expiryDate: addMonths(now, 5),
      batchNumber: 'MTF-1104',
      isDemo: true,
      instructions: 'Take immediately after dinner',
    );
    medicines = [med1, med2, med3, med4];

    final date8AM = atTimeOn(now, 8, 0);
    todaySchedule = [
      ScheduledDose(
        medicineId: med1.id,
        medicineName: 'Paracetamol 500 mg',
        doseDescription: '1 tablet • After food',
        scheduledTime: date8AM,
        isTaken: true,
        takenAt: date8AM,
        assignedMemberName: 'Ayush',
      ),
      ScheduledDose(
        medicineId: med2.id,
        medicineName: 'Vitamin D3 1000 IU',
        doseDescription: '1 capsule • After food',
        scheduledTime: atTimeOn(now, 12, 30),
        assignedMemberName: 'Ayush',
      ),
      ScheduledDose(
        medicineId: med3.id,
        medicineName: 'Atorvastatin 10 mg',
        doseDescription: '1 tablet • Before sleep',
        scheduledTime: atTimeOn(now, 18, 0),
        assignedMemberName: 'Ayush',
      ),
      ScheduledDose(
        medicineId: med4.id,
        medicineName: 'Metformin 500 mg',
        doseDescription: '1 tablet • After dinner',
        scheduledTime: atTimeOn(now, 21, 30),
        assignedMemberName: 'Rohan',
      ),
    ];

    familyMembers = [
      FamilyMember(
        name: 'Rohan',
        relation: 'Father',
        age: 58,
        primaryCondition: 'Diabetes',
        avatarColorHex: '3B82F6',
        notes: 'Low sugar diet prescribed',
        medicationsCount: 2,
        phoneNumber: '+91 98200 11223',
      ),
      FamilyMember(
        name: 'Sunita',
        relation: 'Mother',
        age: 52,
        primaryCondition: 'BP',
        avatarColorHex: 'EC4899',
        notes: 'Allergic to penicillin',
        medicationsCount: 3,
        phoneNumber: '+91 98300 44556',
        vitals: [
          VitalRecord(
            type: VitalType.bloodPressure,
            value: 118,
            secondaryValue: 76,
            status: 'Normal',
          ),
          VitalRecord(type: VitalType.heartRate, value: 76, status: 'Normal'),
          VitalRecord(type: VitalType.bloodSugar, value: 95, status: 'Normal'),
        ],
      ),
      FamilyMember(
        name: 'Ayush',
        relation: 'You',
        age: 20,
        primaryCondition: 'General',
        avatarColorHex: '10B981',
        notes: 'Regular routine',
        medicationsCount: 3,
        phoneNumber: '+91 98765 43210',
      ),
      FamilyMember(
        name: 'Aarav',
        relation: 'Brother',
        age: 10,
        primaryCondition: 'Allergy',
        avatarColorHex: 'F59E0B',
        notes: 'Avoid cold drinks and ice',
        medicationsCount: 1,
        phoneNumber: '+91 98400 77889',
      ),
    ];

    // DataStore.swift:855-874
    vitals = [
      VitalRecord(
        type: VitalType.heartRate,
        value: 72,
        date: now,
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.heartRate,
        value: 75,
        date: now.subtract(const Duration(seconds: 86400)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.heartRate,
        value: 70,
        date: now.subtract(const Duration(seconds: 172800)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.heartRate,
        value: 78,
        date: now.subtract(const Duration(seconds: 259200)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.heartRate,
        value: 72,
        date: now.subtract(const Duration(seconds: 345600)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.bloodPressure,
        value: 118,
        secondaryValue: 76,
        date: now,
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.bloodPressure,
        value: 120,
        secondaryValue: 78,
        date: now.subtract(const Duration(seconds: 86400)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.bloodPressure,
        value: 116,
        secondaryValue: 74,
        date: now.subtract(const Duration(seconds: 172800)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.bloodSugar,
        value: 92,
        date: now,
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.bloodSugar,
        value: 96,
        date: now.subtract(const Duration(seconds: 86400)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.bloodSugar,
        value: 89,
        date: now.subtract(const Duration(seconds: 172800)),
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.temperature,
        value: 36.6,
        date: now,
        status: 'Normal',
      ),
      VitalRecord(
        type: VitalType.steps,
        value: 8240,
        date: now,
        status: 'Goal Met',
      ),
      VitalRecord(
        type: VitalType.sleep,
        value: 7.8,
        date: now,
        status: 'Restful',
      ),
      VitalRecord(
        type: VitalType.weight,
        value: 68.0,
        date: now,
        status: 'Logged',
      ),
    ];

    for (final vital in vitals) {
      vital.isDemo = true;
    }

    adherenceStats = [
      DayDoseStat(dayShort: 'Mon', takenCount: 3, totalCount: 3),
      DayDoseStat(dayShort: 'Tue', takenCount: 3, totalCount: 3),
      DayDoseStat(dayShort: 'Wed', takenCount: 2, totalCount: 3),
      DayDoseStat(dayShort: 'Thu', takenCount: 3, totalCount: 3),
      DayDoseStat(dayShort: 'Fri', takenCount: 3, totalCount: 3),
      DayDoseStat(dayShort: 'Sat', takenCount: 2, totalCount: 3),
      DayDoseStat(dayShort: 'Sun', takenCount: 3, totalCount: 3),
    ];

    // DataStore.swift:886-890
    emergencyContacts = [
      EmergencyContact(
        name: 'Dr. Rajesh Sharma',
        relationship: 'Family Physician',
        phone: '+91 98111 22334',
        isPrimary: true,
      ),
      EmergencyContact(
        name: 'Rohan',
        relationship: 'Father',
        phone: '+91 98200 11223',
      ),
      EmergencyContact(
        name: 'Fortis Emergency',
        relationship: 'Hospital Ambulance',
        phone: '102',
      ),
    ];

    doctors = seedDoctors();
    appointments = [seedAppointment(doctors.first.copy(), now)];

    notifications = [
      AppNotification(
        title: 'Low Stock: Metformin 500 mg',
        message: '4 pills left',
        type: NotificationType.lowStock,
        timestamp: now.subtract(const Duration(seconds: 1800)),
        relatedMedicineId: med4.id,
      ),
      AppNotification(
        title: 'Medicine Expiry Warning: Paracetamol',
        message: 'Batch PCM-9421 expires in 7 days! Please replace or reorder a fresh batch before expiration.',
        type: NotificationType.expiryAlert,
        timestamp: now.subtract(const Duration(seconds: 7200)),
        relatedMedicineId: med1.id,
      ),
      AppNotification(
        title: 'Doctor Appointment Tomorrow',
        message: 'Appointment confirmed with Dr. Rajesh K. Sharma at Fortis at 11:00 AM. Token #CARD-04.',
        type: NotificationType.doctorAppointment,
        timestamp: now.subtract(const Duration(seconds: 14400)),
        relatedDoctorId: doctors.first.id,
      ),
      AppNotification(
        title: 'Dose Reminder: Vitamin D3',
        message: 'Scheduled for 12:30 PM • 1 capsule after food. Keep your daily routine consistent!',
        type: NotificationType.doseReminder,
        timestamp: now.subtract(const Duration(seconds: 21600)),
        isRead: true,
        relatedMedicineId: med2.id,
      ),
    ];
  }

  late final List<Medicine> medicines;
  late final List<ScheduledDose> todaySchedule;
  late final List<FamilyMember> familyMembers;
  late final List<EmergencyContact> emergencyContacts;
  late final List<Doctor> doctors;
  late final List<DoctorAppointment> appointments;
  late final List<VitalRecord> vitals;
  late final List<DayDoseStat> adherenceStats;
  late final List<AppNotification> notifications;
}
