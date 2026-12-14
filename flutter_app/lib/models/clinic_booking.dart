import 'dart:convert';

import 'package:uuid/uuid.dart';

class ClinicBooking {
  const ClinicBooking({
    required this.id,
    required this.placeId,
    required this.contactId,
    required this.patientId,
    required this.startsAt,
    this.doctorName = '',
    this.clinicName = '',
  });

  factory ClinicBooking.confirmed({
    required String placeId,
    required String? contactId,
    required String? patientId,
    required DateTime startsAt,
    required String doctorName,
    required String clinicName,
  }) => ClinicBooking(
    id: const Uuid().v5(
      Namespace.url.value,
      jsonEncode([
        'mediroutine-clinic-booking',
        placeId,
        contactId,
        patientId,
        startsAt.toIso8601String(),
      ]),
    ),
    placeId: placeId,
    contactId: contactId,
    patientId: patientId,
    startsAt: startsAt,
    doctorName: doctorName,
    clinicName: clinicName,
  );

  final String id, placeId, doctorName, clinicName;
  final String? contactId, patientId;

  /// The date and time quoted by the clinic, kept in its local wall time.
  final DateTime startsAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'placeId': placeId,
    'contactId': contactId,
    'patientId': patientId,
    'startsAt': startsAt.toIso8601String(),
    'doctorName': doctorName,
    'clinicName': clinicName,
  };

  static ClinicBooking? tryFromJson(Map<String, dynamic> json) {
    if (json
        case {
          'id': final String id,
          'placeId': final String placeId,
          'startsAt': final String startsAt,
          'contactId': final String? contactId,
          'patientId': final String? patientId,
          'doctorName': final String doctorName,
          'clinicName': final String clinicName,
        }
        when id.isNotEmpty && placeId.isNotEmpty) {
      final time = DateTime.tryParse(startsAt);
      if (time != null && !time.isUtc) {
        return ClinicBooking(
          id: id,
          placeId: placeId,
          contactId: contactId,
          patientId: patientId,
          startsAt: time,
          doctorName: doctorName,
          clinicName: clinicName,
        );
      }
    }
    return null;
  }
}
