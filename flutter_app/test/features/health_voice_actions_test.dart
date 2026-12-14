import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/vital.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_agent_test.dart' show answer, calls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  late AgentTools tools;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance())
      ..load(includeDemoData: true);
    tools = AgentTools(store);
  });

  Future<Map<String, Object?>> act(
    String tool,
    Map<String, dynamic> arguments,
    String question, {
    Future<bool> Function(String)? confirm,
    bool Function()? current,
  }) => tools.runHealthAction(
    tool,
    arguments,
    question: question,
    confirm: confirm ?? (_) async => true,
    isCurrent: current ?? () => true,
  );

  const pressure = {
    'operation': 'log',
    'type': 'bloodPressure',
    'value': 123,
    'secondary': 79,
  };

  test('logs only the exact reading, persists it, and ignores duplicate tool calls', () async {
    expect(store.loggedVitals(null), isEmpty);
    const question = 'Log my blood pressure १२३/७९.';
    expect(await act('health_vitals', pressure, question), {'status': 'done'});
    expect(await act('health_vitals', pressure, question), {'status': 'done'});
    final restored = AppStore(await SharedPreferences.getInstance())..load();
    final reading = restored.loggedVitals(VitalType.bloodPressure).single;
    expect(reading.value, 123);
    expect(reading.secondaryValue, 79);
    expect(restored.loggedVitals(null), hasLength(1));
  });

  test('identifies a complete legacy demo series and preserves actual user entries', () async {
    final demo = store.vitals
        .map((record) => record.toJson()..remove('isDemo'))
        .toList();
    final real = VitalRecord(
      type: VitalType.heartRate,
      value: 72,
      notes: 'Actual reading',
    );
    SharedPreferences.setMockInitialValues({
      AppStore.kVitals: jsonEncode([real.toJson(), ...demo]),
    });
    final restored = AppStore(await SharedPreferences.getInstance())..load();
    expect(restored.loggedVitals(null).single.id, real.id);
  });

  test(
    'rejects fabricated readings, swapped numbers and another profile',
    () async {
      expect(
        await act('health_vitals', pressure, 'Log my BP 79/123'),
        contains('error'),
      );
      expect(
        await act('health_vitals', pressure, 'Log my BP 123'),
        contains('error'),
      );
      expect(
        await act('health_vitals', pressure, 'Log my pulse 123/79'),
        contains('error'),
      );
      store.addFamilyMember(
        name: 'Asha',
        relation: 'Sister',
        age: 30,
        condition: '',
        phone: '',
      );
      expect(
        await act('health_vitals', pressure, 'Log my sister Asha’s BP 123/79'),
        contains('error'),
      );
      expect(store.loggedVitals(null), isEmpty);
    },
  );

  test(
    'a closed turn or declined confirmation keeps vitals unchanged',
    () async {
      const question = 'Log my blood pressure 123/79.';
      expect(
        await act(
          'health_vitals',
          pressure,
          question,
          confirm: (_) async => false,
        ),
        {'status': 'cancelled'},
      );
      var current = true;
      expect(
        await act(
          'health_vitals',
          pressure,
          question,
          current: () => current,
          confirm: (_) async {
            current = false;
            return true;
          },
        ),
        {'status': 'cancelled'},
      );
      expect(store.loggedVitals(null), isEmpty);
    },
  );

  test('matches emergency contacts by spoken evidence and edits only the selected ID', () async {
    const a = '5550101001';
    const b = '5550101002';
    const changed = '5550101003';
    store.addEmergencyContact(name: 'Asha', relationship: 'Sister', phone: a);
    store.addEmergencyContact(name: 'Asha', relationship: 'Friend', phone: b);
    final sibling = store.emergencyContacts.firstWhere(
      (contact) => contact.phone == a,
    );
    final friend = store.emergencyContacts.firstWhere(
      (contact) => contact.phone == b,
    );
    expect(
      await act('emergency_contacts', {
        'operation': 'remove',
        'phone': a,
      }, 'Remove Asha from emergency contacts'),
      contains('error'),
    );
    expect(
      await act('emergency_contacts', {
        'operation': 'edit',
        'new_phone': changed,
      }, 'Change the emergency contact Asha at $a to $changed'),
      {'status': 'done'},
    );
    expect(sibling.phone, changed);
    expect(friend.phone, b);
    await act('emergency_contacts', {
      'operation': 'dial',
    }, 'Open the dialer for emergency contact Asha at $b');
    expect(tools.healthRequest?.contactId, friend.id);
    expect(tools.healthRequest?.panel, HealthVoicePanel.dial);
    expect(
      await act('emergency_contacts', {
        'operation': 'remove',
      }, 'Remove the emergency contact at $b'),
      {'status': 'done'},
    );
    expect(
      store.emergencyContacts.any((contact) => contact.id == friend.id),
      isFalse,
    );
  });

  test(
    'adds only the confirmed contact with a number supplied in the request',
    () async {
      const number = '5550102030';
      const arguments = {
        'operation': 'add',
        'new_name': 'Anika',
        'new_phone': number,
      };
      expect(
        await act(
          'emergency_contacts',
          arguments,
          'Add Anika to emergency contacts',
        ),
        contains('error'),
      );
      final question = 'Add Anika at $number as an emergency contact';
      expect(
        await act(
          'emergency_contacts',
          arguments,
          question,
          confirm: (_) async => false,
        ),
        {'status': 'cancelled'},
      );
      expect(await act('emergency_contacts', arguments, question), {
        'status': 'done',
      });
      expect(await act('emergency_contacts', arguments, question), {
        'status': 'done',
      });
      expect(
        store.emergencyContacts
            .where((contact) => contact.phone == number)
            .single
            .name,
        'Anika',
      );
    },
  );

  testWidgets('Ask Voice opens saved vitals and SOS remains idle', (
    tester,
  ) async {
    const tts = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      tts,
      (call) async => call.method == 'getLanguages' ? <String>[] : 1,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(tts, null));
    final reading = [
      calls([
        ('health_vitals', {'operation': 'history', 'type': 'heartRate'}),
      ]),
      answer('Opening your heart rate history.'),
    ];
    final client = ApiClient(
      baseUrl: 'http://localhost:8000',
      client: MockClient((request) async {
        expect(request.url.path, '/ai/agent');
        expect(jsonDecode(request.body)['action_version'], 8);
        return http.Response(jsonEncode(reading.removeAt(0)), 200);
      }),
    );
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    store.addVital(type: VitalType.heartRate, value: 87);
    await tester.pumpWidget(
      MediRoutineApp(
        store: store,
        api: client,
        launch: const LaunchOptions(noSplash: true),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> send(String question) async {
      final trigger = find.byKey(const Key('home-ask-voice'));
      await tester.ensureVisible(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), question);
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-send')));
      await tester.pumpAndSettle();
    }

    await send('Show my heart rate history');
    expect(find.text('87 bpm'), findsOneWidget);
    expect(find.text('72 bpm'), findsNothing);
    await tester.tap(find.text('Close').last);
    await tester.pumpAndSettle();
    await send('Open SOS');
    expect(find.byKey(const Key('sos-start')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(const Key('sos-seconds')), findsNothing);
    expect(find.byKey(const Key('sos-status')), findsNothing);
    expect(reading, isEmpty);
  });
}
