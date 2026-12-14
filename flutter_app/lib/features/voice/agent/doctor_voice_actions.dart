part of 'agent_tools.dart';

extension DoctorVoiceActions on AgentTools {
  bool isDoctorAction(String name) => const {
    'doctor_listing',
    'verify_doctor_registration',
    'clinic_bookings',
  }.contains(name);

  Future<Map<String, Object?>> runDoctorAction(
    String name,
    Map<String, dynamic> arguments, {
    required String question,
    required String language,
    required Future<bool> Function(String) confirm,
    required bool Function() isCurrent,
  }) async {
    if (name == 'clinic_bookings') {
      return _bookings(arguments, question, language, confirm, isCurrent);
    }
    final api = directory;
    if (api == null) return {'error': 'doctor directory is unavailable'};
    try {
      if (name == 'verify_doctor_registration') {
        final doctor = _value(arguments, 'doctor_name');
        final number = _value(arguments, 'number');
        final council = _value(arguments, 'council');
        if ([doctor, number, council].contains('')) {
          return {
            'error': 'ask for the doctor name, registration number and council',
          };
        }
        final match = await api.verify(doctor, number, council);
        if (!isCurrent()) return {'status': 'cancelled'};
        registration = match;
        openSheet = 'doctor_registration';
        return {
          'status': match.status,
          'doctor': match.name,
          'registration': match.number,
          'council': match.council,
          'qualification': match.qualification,
        };
      }
      return await _listing(
        api,
        arguments,
        question,
        language,
        confirm,
        isCurrent,
      );
    } on ApiException catch (error) {
      return {'error': error.message};
    } on FormatException {
      return {'error': 'The directory returned invalid doctor details.'};
    }
  }

  String _value(Map<String, dynamic> args, String key) {
    final value = AgentTools._text(args[key]);
    return value.length <= 120 ? value : '';
  }

  String _doctorName(String value) => value
      .toLowerCase()
      .replaceFirst(RegExp(r'^\s*(?:dr\.?|doctor)\s+'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{M}0-9]+', unicode: true), ' ')
      .trim();

  Future<Map<String, Object?>> _listing(
    DoctorDirectoryApi api,
    Map<String, dynamic> args,
    String question,
    String language,
    Future<bool> Function(String) confirm,
    bool Function() isCurrent,
  ) async {
    final query = _value(args, 'doctor_name');
    final area = _value(args, 'area');
    final operation = _value(args, 'operation');
    if (_doctorName(query).isEmpty ||
        !{'open', 'dial', 'save'}.contains(operation)) {
      return {'error': 'ask for a specific doctor or clinic name'};
    }
    final requestedContact = _value(args, 'clinic_name');
    final family = store.sync.familyCode;
    final location = area.isEmpty
        ? await (locate ?? EmergencyLocationService().load)()
        : null;
    if (!isCurrent()) return {'status': 'cancelled'};
    if (area.isEmpty && location?.available != true) {
      return {
        'error': 'ask for a town or PIN code to look up the named doctor',
      };
    }
    double? approximate(double? value) =>
        value == null ? null : double.parse(value.toStringAsFixed(2));
    final result = await api.search(
      area: area,
      latitude: approximate(location?.latitude),
      longitude: approximate(location?.longitude),
      name: query,
      specialty: 'All',
      language: language,
    );
    if (!isCurrent()) return {'status': 'cancelled'};
    final exact = result.doctors
        .where(
          (doctor) =>
              _doctorName(doctor.name) == _doctorName(query) ||
              _doctorName(doctor.name.split(RegExp(r'\s+[|–—-]\s+')).first) ==
                  _doctorName(query),
        )
        .toList();
    if (exact.length != 1) {
      doctorSearch = (specialty: 'All', area: area, name: query);
      openSheet = 'doctor_search';
      return {
        'status': 'opening matching listings for selection',
        'matches': exact.length,
      };
    }
    final profile = await api.profile(exact.single.id, language);
    if (!isCurrent()) return {'status': 'cancelled'};
    if (profile.listing.id != exact.single.id) {
      return {'error': 'Doctor listing changed. Search again.'};
    }
    doctorProfile = profile;
    if (operation == 'open') {
      openSheet = 'doctor_profile';
      return {
        'status': 'opening doctor profile',
        'doctor': profile.listing.name,
      };
    }
    final contacts = profile.appointmentContacts
        .where(
          (contact) =>
              requestedContact.isEmpty ||
              _doctorName(requestedContact) == _doctorName(contact.clinicName),
        )
        .toList();
    final contact = contacts.length == 1 ? contacts.single : null;
    if (operation == 'dial') {
      if (contact == null ||
          _negativeBookingInstruction(question) ||
          (requestedContact.isNotEmpty &&
              !mentionsProfile(question, requestedContact)) ||
          !RegExp(
            r'\b(call|dial|phone|appointment number|book an appointment|reschedule|cancel with the clinic)\b|कॉल|फ़ोन|फोन|డయల్|அழை|ഡയൽ|કૉલ|ಕರೆ',
            caseSensitive: false,
          ).hasMatch(question) ||
          !mentionsProfile(_doctorName(question), _doctorName(query))) {
        openSheet = 'clinic_contact';
        return {'status': 'opening clinic contact selection'};
      }
      clinicDial = contact;
      openSheet = 'clinic_dial';
      return {
        'status': 'opening the phone dialer for the clinic',
        'clinic': contact.clinicName,
      };
    }
    if (contact == null &&
        (profile.appointmentContacts.length > 1 ||
            requestedContact.isNotEmpty)) {
      return {
        'error': 'ask which source-listed clinic confirmed the appointment',
      };
    }
    final patient = _bookingPatient(args, question);
    if (patient == null) {
      return {'error': 'ask which exact family profile the appointment is for'};
    }
    final date = _bookingDate(_value(args, 'starts_at'));
    if (date == null ||
        date.isBefore(store.now) ||
        args['clinic_confirmed'] != true) {
      return {
        'error': 'ask for the exact future date and time already confirmed by the clinic',
      };
    }
    if (_negativeBookingInstruction(question)) {
      return {'status': 'kept the saved bookings unchanged'};
    }
    final share =
        args['private'] == true ||
            RegExp(
              r'\b(private|only on (?:this|my) phone)\b',
              caseSensitive: false,
            ).hasMatch(question)
        ? null
        : family;
    if (share != null && patient.id == null) {
      return {'error': 'choose the family profile before sharing'};
    }
    final spoken =
        RegExp(
          r'\bconfirmed\b|पुष्टि|पक्का',
          caseSensitive: false,
        ).hasMatch(question) &&
        RegExp(
          r'\b(save|record|log|add)\b|सेव|दर्ज',
          caseSensitive: false,
        ).hasMatch(question);
    final doctor = profile.listing.name;
    if (!spoken ||
        !mentionsProfile(_doctorName(question), _doctorName(query)) ||
        (requestedContact.isNotEmpty &&
            !mentionsProfile(question, requestedContact)) ||
        !bookingTimeWasSpoken(question, date, store.now)) {
      final when = DateFormat('d MMM yyyy, h:mm a').format(date);
      final prompt =
          'Save the clinic-confirmed appointment with $doctor on $when for ${patient.label}?';
      if (!await confirm(prompt)) return {'status': 'cancelled by the user'};
    }
    if (!isCurrent()) return {'status': 'cancelled'};
    final booking = profile.confirmedBooking(
      contact: contact,
      patientId: patient.id,
      startsAt: date,
    );
    if (!store.saveClinicBooking(booking, shareWithFamily: share)) {
      return {
        'error': 'The selected family or profile changed. Choose it again.',
      };
    }
    bookingPatientFilter = patient.id ?? '';
    openSheet = 'bookings';
    return {
      'status': 'saved the clinic-confirmed time',
      'date': date.toIso8601String(),
      'family_shared': share != null,
    };
  }

  bool _negativeBookingInstruction(String question) => RegExp(
    r"\b(?:don.t|do not|never|not confirmed|hasn.t confirmed|if .*confirms|what if)\b|मत |नहीं",
    caseSensitive: false,
  ).hasMatch(question);

  DateTime? _bookingDate(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$')
        .firstMatch(value);
    if (match == null) return null;
    final date = DateTime.tryParse(value);
    if (date == null ||
        DateFormat("yyyy-MM-dd'T'HH:mm").format(date) != value) {
      return null;
    }
    return date;
  }

  ({String? id, String label})? _bookingPatient(
    Map<String, dynamic> args,
    String question,
  ) {
    final requested = _requestedProfileId(question);
    final specified = _value(args, 'member_id');
    if (requested != null && specified.isNotEmpty && requested != specified) {
      return null;
    }
    if (requested == null &&
        (store.familyMembers.any(
              (member) =>
                  mentionsProfile(question, member.name) &&
                  !store.isThisPhone(member),
            ) ||
            refersToAnotherPerson(question))) {
      return null;
    }
    final id = requested ?? store.thisPhoneProfile?.id;
    if (specified.isNotEmpty && specified != id) return null;
    return (id: id, label: id == null ? store.userName : _profileLabel(id));
  }

  Future<Map<String, Object?>> _bookings(
    Map<String, dynamic> args,
    String question,
    String language,
    Future<bool> Function(String) confirm,
    bool Function() isCurrent,
  ) async {
    final operation = _value(args, 'operation');
    final patient = _bookingPatient(args, question);
    final all = args['all_patients'] == true;
    if (!all && patient == null) {
      return {'error': 'ask which exact profile to use'};
    }
    final records = store.clinicBookings.where(
      (record) => all || record.patientId == patient?.id,
    );
    if (operation == 'open' || operation == 'list') {
      final shouldOpen =
          operation == 'open' ||
          RegExp(
            r'^\s*(?:(?:please|can you)\s+)?(?:open|show)\b|खोलो|दिखाओ',
            caseSensitive: false,
          ).hasMatch(question);
      if (shouldOpen) {
        bookingPatientFilter = all ? null : patient?.id ?? '';
        openSheet = 'bookings';
      }
      final visible = records.take(20).toList();
      final api = directory;
      final names = <String, String>{};
      if (!shouldOpen && api != null) {
        final unknown = visible
            .where((record) => record.doctorName.isEmpty)
            .map((record) => record.placeId)
            .toSet()
            .take(8);
        await Future.wait(
          unknown.map((id) async {
            try {
              final profile = await api.profile(id, language);
              if (profile.listing.id == id) names[id] = profile.listing.name;
            } on ApiException {
              // A cached booking still has a valid ID and time.
            }
          }),
        );
        if (!isCurrent()) return {'status': 'cancelled'};
      }
      return {
        'status': shouldOpen
            ? 'opening bookings for the requested profile'
            : 'saved bookings',
        'bookings': [
          for (final record in visible)
            {
              'id': record.id,
              'patient_id': record.patientId,
              'date': record.startsAt.toIso8601String(),
              'doctor': names[record.placeId] ?? record.doctorName,
              'clinic': record.clinicName,
              'shared': store.isFamilyClinicBooking(record),
            },
        ],
      };
    }
    if (operation != 'remove') return {'error': 'unknown booking action'};
    if (_negativeBookingInstruction(question) ||
        !RegExp(
          r'\b(remove|delete|forget)\b|हटा|मिटा',
          caseSensitive: false,
        ).hasMatch(question)) {
      return {
        'error': 'do not remove a saved record unless the user asks to remove it from the app',
      };
    }
    final id = AgentTools._text(args['booking_id']);
    final requested = _requestedProfileId(question);
    final matches = records
        .where(
          (record) =>
              record.id == id &&
              (requested == null || record.patientId == requested) &&
              (args['shared'] == null ||
                  store.isFamilyClinicBooking(record) == args['shared']),
        )
        .toList();
    if (matches.length != 1) {
      return {'error': 'look up and select one saved appointment'};
    }
    final booking = matches.single;
    final member = store.familyMembers
        .where((m) => m.id == booking.patientId)
        .firstOrNull;
    final who = member == null
        ? store.userName
        : store.memberPickerLabel(member);
    final when = DateFormat('d MMM yyyy, h:mm a').format(booking.startsAt);
    final where = store.isFamilyClinicBooking(booking)
        ? 'Family Sync'
        : 'this phone';
    if (!await confirm(
      'Remove the saved appointment on $when for $who from $where?',
    )) {
      return {'status': 'cancelled by the user'};
    }
    if (!isCurrent() || !store.clinicBookings.contains(booking)) {
      return {'status': 'cancelled'};
    }
    store.removeClinicBooking(booking);
    return {'status': 'removed from saved appointments'};
  }
}
