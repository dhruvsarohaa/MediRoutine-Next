import '../../core/api/api_client.dart';
import '../../models/clinic_booking.dart';

const doctorSearchSpecialties = [
  'All',
  'General Medicine',
  'Cardiology',
  'Diabetology',
  'Pediatrics',
  'Neurology',
  'Orthopedics',
  'Dermatology',
  'Gynecology',
];

typedef DoctorSearchRequest = ({String specialty, String area, String name});

class DoctorListing {
  DoctorListing.fromJson(Map<String, dynamic> json)
    : id = json['placeId'] as String,
      name = json['name'] as String,
      address = json['address'] as String? ?? '',
      mapsUrl = publicDoctorUrl(json['mapsUrl']),
      rating = (json['rating'] as num?)?.toDouble(),
      ratingCount = json['ratingCount'] as int?,
      distance = (json['distanceKm'] as num?)?.toDouble(),
      source = json['source'] as String? ?? 'google',
      sourceDate = json['sourceDate'] as String?,
      publishedRegistration = json['hasPublishedRegistration'] == true;

  final String id, name, address;
  final Uri? mapsUrl;
  final double? rating, distance;
  final int? ratingCount;
  final bool publishedRegistration;
  final String source;
  final String? sourceDate;
  bool get isOpenStreetMap => source == 'openstreetmap';
}

typedef DoctorSearchResult = ({
  List<DoctorListing> doctors,
  bool expanded,
  String? sourceDate,
});

Uri? publicDoctorUrl(Object? value) {
  final uri = value is String ? Uri.tryParse(value) : null;
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

class DoctorProfile {
  DoctorProfile.fromJson(Map<String, dynamic> json)
    : listing = DoctorListing.fromJson(json),
      phone = json['phone'] as String? ?? '',
      website = publicDoctorUrl(json['website']),
      registration = json['registry'] == null
          ? null
          : RegistryMatch.fromJson(json['registry'] as Map<String, dynamic>),
      registrationFee = json['registrationFee'] as Map<String, dynamic>?,
      consultationFee = json['consultationFee'] as Map<String, dynamic>?,
      publishedQualification =
          json['publishedQualification'] as Map<String, dynamic>?,
      reviews = _rows(json, 'reviews'),
      otherReviews = _rows(json, 'otherReviews'),
      appointmentContacts = [
        for (final row in _rows(json, 'appointmentContacts'))
          ?ClinicAppointmentContact.tryFromJson(row),
      ],
      attributions = _rows(json, 'attributions');

  static List<Map<String, dynamic>> _rows(Map<String, dynamic> j, String key) =>
      (j[key] as List? ?? []).whereType<Map<String, dynamic>>().toList();

  final DoctorListing listing;
  final String phone;
  final Uri? website;
  final RegistryMatch? registration;
  final Map<String, dynamic>? registrationFee,
      consultationFee,
      publishedQualification;
  final List<Map<String, dynamic>> reviews, otherReviews, attributions;
  final List<ClinicAppointmentContact> appointmentContacts;

  ClinicBooking confirmedBooking({
    required ClinicAppointmentContact? contact,
    required String? patientId,
    required DateTime startsAt,
  }) => ClinicBooking.confirmed(
    placeId: listing.id,
    contactId: contact?.id,
    patientId: patientId,
    startsAt: startsAt,
    doctorName: listing.isOpenStreetMap ? listing.name : '',
    clinicName: contact?.source == 'Google Maps'
        ? ''
        : contact?.clinicName ?? '',
  );
}

class ClinicAppointmentContact {
  const ClinicAppointmentContact({
    required this.id,
    required this.clinicName,
    required this.address,
    required this.phone,
    required this.source,
    required this.url,
  });

  final String id, clinicName, address, phone, source;
  final Uri? url;

  static ClinicAppointmentContact? tryFromJson(Map<String, dynamic> json) {
    if (json
        case {
          'id': final String id,
          'clinicName': final String clinic,
          'address': final String address,
          'phone': final String phone,
          'source': final String source,
        }
        when RegExp(r'^\+?[0-9]{7,15}$').hasMatch(phone)) {
      return ClinicAppointmentContact(
        id: id,
        clinicName: clinic,
        address: address,
        phone: phone,
        source: source,
        url: publicDoctorUrl(json['url']),
      );
    }
    return null;
  }
}

class RegistryMatch {
  RegistryMatch.fromJson(Map<String, dynamic> json)
    : status = json['status'] as String,
      name = json['name'] as String?,
      number = json['registrationNumber'] as String?,
      council = json['council'] as String?,
      qualification = json['qualification'] as String?;

  final String status;
  final String? name, number, council, qualification;
}

class DoctorDirectoryApi {
  DoctorDirectoryApi(this._client);

  final ApiClient _client;

  Uri? get origin {
    final uri = publicDoctorUrl(_client.configuredBaseUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    return uri;
  }

  Future<Map<String, dynamic>> _query(
    String endpoint,
    Map<String, dynamic> body,
  ) {
    if (origin == null) {
      throw const ApiException(
        'The live doctor directory needs the configured HTTPS server.',
      );
    }
    return _client.postJson(
      '/doctors/$endpoint',
      body,
      timeout: const Duration(seconds: 28),
      useConfiguredServer: true,
    );
  }

  Future<DoctorSearchResult> search({
    double? latitude,
    double? longitude,
    required String area,
    required String name,
    required String specialty,
    required String language,
  }) async {
    final response = await _query('search', {
      'latitude': ?latitude,
      'longitude': ?longitude,
      'area': area,
      'query': name,
      'specialty': specialty,
      'language': language,
    });
    return (
      doctors: [
        for (final row
            in (response['doctors'] as List).whereType<Map<String, dynamic>>())
          DoctorListing.fromJson(row),
      ],
      expanded: response['expanded'] == true,
      sourceDate: response['sourceDate'] as String?,
    );
  }

  Future<DoctorProfile> profile(String id, String language) async =>
      DoctorProfile.fromJson(
        await _query('profile', {'placeId': id, 'language': language}),
      );

  Future<RegistryMatch> verify(
    String name,
    String number,
    String council,
  ) async => RegistryMatch.fromJson(
    await _query('registration', {
      'doctorName': name,
      'registrationNumber': number,
      'council': council,
    }),
  );
}
