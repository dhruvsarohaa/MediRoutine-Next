import 'package:intl/intl.dart';

import '../core/util/dates.dart';
import 'medicine.dart';

/// `struct Doctor` (Models.swift:215-234). The SF Symbol `avatarSystemName` is dropped: the UI
/// uses one fixed icon, as every seeded doctor uses the default.
class Doctor {
  Doctor({
    String? id,
    required this.name,
    required this.specialty,
    required this.hospital,
    required this.experienceYears,
    required this.rating,
    required this.consultationFee,
    required this.degrees,
    List<String>? availableSlots,
    List<String>? filledSlots,
    List<String>? surgerySlots,
    List<String>? breakSlots,
    this.waitingQueueCount = 3,
    this.avgWaitMinutes = 12,
    this.roomNumber = 'Room 204',
    this.isEmergencyAvailable = true,
    this.about = 'Specialist in comprehensive diagnostic and preventive therapeutic medicine.',
  }) : id = id ?? newId(),
       availableSlots =
           availableSlots ??
           ['09:30 AM', '11:00 AM', '02:30 PM', '04:45 PM', '06:15 PM'],
       filledSlots = filledSlots ?? ['10:15 AM', '01:00 PM', '03:30 PM'],
       surgerySlots = surgerySlots ?? ['11:45 AM', '02:00 PM'],
       breakSlots = breakSlots ?? ['01:30 PM'];

  final String id;
  String name;
  String specialty;
  String hospital;
  int experienceYears;
  double rating;
  String consultationFee;
  String degrees;
  List<String> availableSlots;
  List<String> filledSlots;
  List<String> surgerySlots;
  List<String> breakSlots;
  int waitingQueueCount;
  int avgWaitMinutes;
  String roomNumber;
  bool isEmergencyAvailable;
  String about;

  /// A value copy, like a Swift struct assignment.
  Doctor copy() => Doctor.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'specialty': specialty,
    'hospital': hospital,
    'experienceYears': experienceYears,
    'rating': rating,
    'consultationFee': consultationFee,
    'degrees': degrees,
    'availableSlots': availableSlots,
    'filledSlots': filledSlots,
    'surgerySlots': surgerySlots,
    'breakSlots': breakSlots,
    'waitingQueueCount': waitingQueueCount,
    'avgWaitMinutes': avgWaitMinutes,
    'roomNumber': roomNumber,
    'isEmergencyAvailable': isEmergencyAvailable,
    'about': about,
  };

  factory Doctor.fromJson(Map<String, dynamic> j) => Doctor(
    id: j['id'] as String,
    name: j['name'] as String,
    specialty: j['specialty'] as String,
    hospital: j['hospital'] as String,
    experienceYears: j['experienceYears'] as int,
    rating: (j['rating'] as num).toDouble(),
    consultationFee: j['consultationFee'] as String,
    degrees: j['degrees'] as String,
    availableSlots: List<String>.from(j['availableSlots'] as List),
    filledSlots: List<String>.from(j['filledSlots'] as List),
    surgerySlots: List<String>.from(j['surgerySlots'] as List),
    breakSlots: List<String>.from(j['breakSlots'] as List),
    waitingQueueCount: j['waitingQueueCount'] as int,
    avgWaitMinutes: j['avgWaitMinutes'] as int,
    roomNumber: j['roomNumber'] as String,
    isEmergencyAvailable: j['isEmergencyAvailable'] as bool,
    about: j['about'] as String,
  );
}

/// `enum AppointmentStatus` (Models.swift:263-268).
enum AppointmentStatus {
  confirmed('Confirmed'),
  scheduled('Scheduled'),
  completed('Completed'),
  cancelled('Cancelled');

  const AppointmentStatus(this.value);

  final String value;

  static AppointmentStatus fromValue(Object? v) =>
      AppointmentStatus.values.firstWhere(
        (e) => e.value == v,
        orElse: () => AppointmentStatus.confirmed,
      );
}

/// `struct DoctorAppointment` (Models.swift:270-287).
class DoctorAppointment {
  DoctorAppointment({
    String? id,
    required this.doctor,
    required this.patientName,
    required this.appointmentDate,
    required this.timeSlot,
    required this.tokenNumber,
    this.status = AppointmentStatus.confirmed,
    this.reasonForVisit = 'Routine Health Consultation',
    this.isVirtual = false,
    this.clinicAddress = 'Fortis Memorial Research Institute, Gurugram',
  }) : id = id ?? newId();

  final String id;
  Doctor doctor;
  String patientName;
  DateTime appointmentDate;
  String timeSlot;
  String tokenNumber;
  AppointmentStatus status;
  String reasonForVisit;
  bool isVirtual;
  String clinicAddress;

  /// "EEE, MMM d, yyyy" (Models.swift:282-286).
  String get formattedDate =>
      DateFormat('EEE, MMM d, yyyy').format(appointmentDate);

  Map<String, dynamic> toJson() => {
    'id': id,
    'doctor': doctor.toJson(),
    'patientName': patientName,
    'appointmentDate': appointmentDate.toIso8601String(),
    'timeSlot': timeSlot,
    'tokenNumber': tokenNumber,
    'status': status.value,
    'reasonForVisit': reasonForVisit,
    'isVirtual': isVirtual,
    'clinicAddress': clinicAddress,
  };

  factory DoctorAppointment.fromJson(Map<String, dynamic> j) =>
      DoctorAppointment(
        id: j['id'] as String,
        doctor: Doctor.fromJson(j['doctor'] as Map<String, dynamic>),
        patientName: j['patientName'] as String,
        appointmentDate: parseDate(j['appointmentDate'])!,
        timeSlot: j['timeSlot'] as String,
        tokenNumber: j['tokenNumber'] as String,
        status: AppointmentStatus.fromValue(j['status']),
        reasonForVisit: j['reasonForVisit'] as String,
        isVirtual: j['isVirtual'] as bool,
        clinicAddress: j['clinicAddress'] as String,
      );
}
