import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/doctors/doctor_directory_api.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/features/voice/agent/voice_agent.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';
import 'voice_agent_test.dart' show ScriptedBackend, answer, calls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 7, 12);
  const listing = {
    'placeId': 'qa-doctor',
    'name': 'Dr. Sample Patel | Cardiology',
  };
  const contact = {
    'id': 'clinic-a',
    'clinicName': 'Fixture Heart Clinic',
    'address': 'Fixture, Delhi',
    'phone': '2025550108',
    'source': 'Google Maps',
  };
  const command = {'doctor_name': 'Dr Sample Patel', 'area': 'Delhi'};
  late AppStore store;
  late AgentTools tools;
  late List<Map<String, Object>> contacts;
  late List<Map<String, String>> listings;
  late List<String> prompts;

  Future<AppStore> phone() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore(await SharedPreferences.getInstance(), clock: () => now)
      ..load();
  }

  setUp(() async {
    contacts = [contact];
    listings = [listing];
    prompts = [];
    final api = ApiClient(
      baseUrl: 'https://directory.test',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode(switch (request.url.path) {
            '/doctors/search' => {'doctors': listings},
            '/doctors/profile' => {...listing, 'appointmentContacts': contacts},
            '/doctors/registration' => {
              'status': 'matched',
              'registrationNumber': 'QA123',
            },
            _ => throw StateError(request.url.path),
          }),
          200,
        ),
      ),
    );
    addTearDown(api.close);
    store = await phone();
    tools = AgentTools(store, directory: DoctorDirectoryApi(api));
  });

  Future<Map<String, Object?>> act(
    String name,
    Map<String, Object> args,
    String request, {
    bool allow = false,
  }) => tools.runDoctorAction(
    name,
    args,
    question: request,
    language: 'en',
    confirm: (prompt) async {
      prompts.add(prompt);
      return allow;
    },
    isCurrent: () => true,
  );

  test(
    'Ask Voice opens a matched sourced profile and registration result',
    () async {
      final backend = ScriptedBackend([
        calls([
          ('doctor_listing', {...command, 'operation': 'open'}),
        ]),
        answer('Opening the doctor profile.'),
      ]);
      await VoiceAgent(
        api: backend.api,
        tools: tools,
        confirm: (_) async => false,
      ).ask(
        question: 'Open Dr Sample Patel in Delhi.',
        history: const [],
        languageCode: 'en-IN',
        now: now,
        userName: store.userName,
      );
      expect(tools.openSheet, 'doctor_profile');
      expect(tools.doctorProfile?.listing.id, 'qa-doctor');
      await act('verify_doctor_registration', {
        'doctor_name': 'Sample Patel',
        'number': 'QA123',
        'council': 'Delhi',
      }, 'Check QA123 with Delhi for Sample Patel.');
      expect(tools.openSheet, 'doctor_registration');
      expect(tools.registration?.number, 'QA123');
    },
  );

  test('dialer uses the sourced number and waits when doctor or contact is ambiguous', () async {
    Future<void> dial() => act('doctor_listing', {
      ...command,
      'operation': 'dial',
      'phone': '9999999999',
    }, 'Call Dr Sample Patel in Delhi.');
    await dial();
    expect(tools.clinicDial?.phone, '2025550108');
    expect(tools.openSheet, 'clinic_dial');
    tools.beginTurn();
    contacts.add({...contact, 'id': 'clinic-b', 'clinicName': 'Other Clinic'});
    await dial();
    expect(tools.clinicDial, isNull);
    expect(tools.openSheet, 'clinic_contact');
    tools.beginTurn();
    listings.add({...listing, 'placeId': 'other-doctor'});
    await dial();
    expect(tools.clinicDial, isNull);
    expect(tools.openSheet, 'doctor_search');
  });

  test('confirmed bookings and removals sync only for the selected same-name profile', () async {
    final first = store.addFamilyMember(
      name: 'Asha',
      relation: 'Mother',
      age: 55,
      condition: '',
      phone: '',
    );
    final second = store.addFamilyMember(
      name: 'Asha',
      relation: 'Sister',
      age: 30,
      condition: '',
      phone: '',
    );
    final cloud = FakeCloud();
    await store.attachSync(FakeSyncService(cloud));
    final family = await store.createFamily();
    final other = await phone();
    await other.attachSync(FakeSyncService(cloud));
    await other.joinFamily(family);
    const said =
        'Save the confirmed appointment for Asha my sister with Dr Sample Patel in Delhi tomorrow at 4 PM.';
    final args = {
      ...command,
      'operation': 'save',
      'clinic_confirmed': true,
      'starts_at': '2026-12-08T16:00',
      'member_id': second.id,
    };
    expect(
      await act('doctor_listing', {...args, 'member_id': first.id}, said),
      contains('error'),
    );
    expect(
      await act('doctor_listing', {...args, 'clinic_confirmed': false}, said),
      contains('error'),
    );
    expect(store.clinicBookings, isEmpty);
    expect(
      await act('doctor_listing', args, said),
      containsPair('family_shared', true),
    );
    expect(prompts, isEmpty);
    final record = store.clinicBookings.single;
    expect(record.patientId, second.id);
    expect(other.clinicBookings.single.patientId, second.id);
    expect(tools.bookingPatientFilter, second.id);
    await act(
      'doctor_listing',
      args,
      said.replaceFirst('tomorrow', 'on 8 December 2026'),
    );
    expect(prompts, isEmpty);
    expect(other.clinicBookings, hasLength(1));
    final filtered = await act('clinic_bookings', {
      'operation': 'list',
      'member_id': first.id,
    }, 'Open the bookings for Asha my mother.');
    expect(filtered['bookings'], isEmpty);
    expect(tools.bookingPatientFilter, first.id);
    final remove = {
      'operation': 'remove',
      'member_id': second.id,
      'booking_id': record.id,
    };
    await act(
      'clinic_bookings',
      remove,
      'Cancel at the clinic for Asha my sister.',
    );
    expect(prompts, isEmpty);
    await act(
      'clinic_bookings',
      remove,
      'Remove the saved appointment for Asha my sister.',
    );
    expect(prompts, hasLength(1));
    expect(other.clinicBookings, hasLength(1));
    await act(
      'clinic_bookings',
      remove,
      'Remove the saved appointment for Asha my sister.',
      allow: true,
    );
    expect(other.clinicBookings, isEmpty);
    expect(store.clinicBookings, isEmpty);
  });
}
