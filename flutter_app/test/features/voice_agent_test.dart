import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediroutine/core/api/ai_api.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/vault/vault_api.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/features/voice/agent/voice_agent.dart';
import 'package:mediroutine/models/medical_document.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';

/// A scripted backend: each POST /ai/agent returns the next reply and records what the app sent.
class ScriptedBackend {
  ScriptedBackend(this.replies);
  final List<Map<String, dynamic>> replies;
  final sent = <Map<String, dynamic>>[];

  AiApi get api => AiApi(
    ApiClient(
      baseUrl: 'http://test',
      client: MockClient((req) async {
        expect(req.url.path, '/ai/agent');
        sent.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode(replies.removeAt(0)),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    ),
  );
}

Map<String, dynamic> calls(List<(String, Map<String, dynamic>)> c) => {
  'tool_calls': [
    for (final (i, call) in c.indexed)
      {'id': 'c$i', 'name': call.$1, 'arguments': call.$2},
  ],
  'assistant_message': {
    'role': 'assistant',
    'content': null,
    'tool_calls': [
      for (final (i, call) in c.indexed)
        {
          'id': 'c$i',
          'type': 'function',
          'function': {'name': call.$1, 'arguments': jsonEncode(call.$2)},
        },
    ],
  },
};

Map<String, dynamic> answer(String text) => {'answer': text};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
  });

  Future<AgentOutcome> ask(
    ScriptedBackend backend, {
    bool confirmWith = true,
    List<String>? asked,
    String question = 'question',
    bool Function()? isCurrent,
  }) =>
      VoiceAgent(
        api: backend.api,
        tools: AgentTools(store),
        confirm: (q) async {
          asked?.add(q);
          return confirmWith;
        },
      ).ask(
        question: question,
        history: const [],
        languageCode: 'en-IN',
        now: store.now,
        userName: 'Ayush',
        isCurrent: isCurrent,
      );

  group('Vault lookup', () {
    late String mother;
    late String sister;
    late int familyRequests;
    late bool familyOffline;
    late VaultApi vault;

    setUp(() async {
      mother = store
          .addFamilyMember(
            name: 'Asha',
            relation: 'Mother',
            age: 55,
            condition: '',
            phone: '',
          )
          .id;
      sister = store
          .addFamilyMember(
            name: 'Asha',
            relation: 'Sister',
            age: 30,
            condition: '',
            phone: '',
          )
          .id;
      await store.attachSync(FakeSyncService(FakeCloud()));
      final family = await store.createFamily();
      MedicalDocument record(
        String id,
        String title,
        String patient, {
        List<String>? tags,
      }) => MedicalDocument(
        id: id,
        title: title,
        category: DocumentCategory.labReport,
        doctorOrLabName: 'Test Lab',
        patientName: 'Synthetic patient',
        patientId: patient,
        summary: 'Summary for $title',
        rawClinicalReportText: 'Private original transcript',
        tags: tags,
      );
      store.addMedicalDocument(
        record('local-sister', 'Sister local report', sister),
      );
      store.addMedicalDocument(
        record('local-mother', 'Mother local report', mother),
      );
      store.addMedicalDocument(
        record(
          'local-self',
          'Caller local report',
          store.personalVaultPatientId!,
        ),
      );
      final shared = [
        record('synced-sister', 'Sister synced report', sister, tags: ['CBC']),
        record('synced-mother', 'Mother synced report', mother),
        record('local-sister', 'Older copy of sister local report', sister),
      ];
      familyRequests = 0;
      familyOffline = false;
      vault = VaultApi(
        ApiClient(
          baseUrl: 'https://vault.example',
          client: MockClient((request) async {
            familyRequests++;
            expect(request.url.path, '/vault/family/list');
            expect(jsonDecode(request.body)['family'], family);
            if (familyOffline) return http.Response('{}', 503);
            return http.Response(
              jsonEncode({
                'records': [
                  for (final doc in shared)
                    {'document': doc.toJson(), 'canUnshare': false},
                ],
              }),
              200,
            );
          }),
        ),
      );
    });

    Future<Map<String, dynamic>> lookup(
      String question, [
      Map<String, dynamic> arguments = const {},
    ]) async {
      final backend = ScriptedBackend([
        calls([('get_documents', arguments)]),
        answer('I checked the saved records.'),
      ]);
      final agent = VoiceAgent(
        api: backend.api,
        tools: AgentTools(store, vault: vault),
        confirm: (prompt) async {
          fail('A resolved read-only lookup should not prompt again: $prompt');
        },
      );
      await agent.ask(
        question: question,
        history: const [],
        languageCode: 'en-IN',
        now: store.now,
        userName: store.userName,
      );
      final messages = backend.sent.last['messages'] as List;
      return jsonDecode(messages.last['content'] as String)
          as Map<String, dynamic>;
    }

    test('legacy lookup resolves a localized same-name request and returns only that patient', () async {
      final result = await lookup(
        'मेरी बहन आशा की कौन सी रिपोर्ट सहेजी गई हैं?',
      );
      expect(
        (result['documents'] as List).map((doc) => doc['title']),
        unorderedEquals(['Sister local report', 'Sister synced report']),
      );
      expect(result['matched_count'], 2);
      expect(result['family_records_available'], isTrue);
      expect(
        jsonEncode(result),
        isNot(contains('Private original transcript')),
      );
      expect(familyRequests, 1);
    });

    test(
      'an ambiguous name or conflicting ID cannot expose other profiles',
      () async {
        expect(
          await lookup('Which reports are saved for Asha?'),
          contains('error'),
        );
        expect(
          await lookup('Which reports are saved for my sister Asha?', {
            'member_id': mother,
          }),
          contains('error'),
        );
        expect(familyRequests, 0);
      },
    );

    test('unqualified lookup defaults to my records, and filters match Vault search', () async {
      final personal = await lookup('What medical records do I have?');
      expect(
        (personal['documents'] as List).single['title'],
        'Caller local report',
      );
      final filtered = await lookup(
        'Which CBC lab reports are saved for my sister Asha?',
        {'member_id': sister, 'query': 'CBC', 'category': 'labReport'},
      );
      expect(
        (filtered['documents'] as List).single['title'],
        'Sister synced report',
      );
      expect(filtered['matched_count'], 1);
    });

    test('family network failure still returns scoped local documents and marks the lookup incomplete', () async {
      familyOffline = true;
      final result = await lookup(
        'Which reports are saved for my sister Asha?',
      );
      expect(
        (result['documents'] as List).single['title'],
        'Sister local report',
      );
      expect(result['family_records_available'], isFalse);
    });

    test('large Vault lookups fit the agent tool message limit', () async {
      for (var index = 0; index < 21; index++) {
        store.addMedicalDocument(
          MedicalDocument(
            title: 'Long record $index${'\n' * 1000}',
            doctorOrLabName: '\t' * 400,
            category: DocumentCategory.labReport,
            patientId: sister,
            summary: '\u0000' * 300,
          ),
        );
      }
      final result = await lookup(
        'Which reports are saved for my sister Asha?',
      );
      expect(result['matched_count'], 23);
      expect((result['documents'] as List).length, lessThan(20));
      expect(jsonEncode(result).length, lessThan(12000));
    });
  });

  const localizedVaultRequests = {
    'Hindi': 'मेरी बहन आशा की लैब रिपोर्ट खोलो।',
    'Marathi': 'माझी बहीण आशा हिचा लॅब रिपोर्ट उघडा.',
    'Bengali': 'আমার বোন আশা এর রিপোর্ট খুলুন।',
    'Gujarati': 'મારી બહેન આશા નો રિપોર્ટ ખોલો.',
    'Punjabi': 'ਮੇਰੀ ਭੈਣ ਆਸ਼ਾ ਦੀ ਰਿਪੋਰਟ ਖੋਲ੍ਹੋ।',
    'Tamil': 'என் சகோதரி ஆஷா பற்றிய அறிக்கையைத் திறக்கவும்.',
    'Telugu': 'నా సోదరి ఆశా నివేదికను తెరవండి.',
    'Kannada': 'ನನ್ನ ಸಹೋದರಿ ಆಶಾ ಅವರ ವರದಿಯನ್ನು ತೆರೆಯಿರಿ.',
    'Malayalam': 'എന്റെ സഹോദരി ആശാ യുടെ റിപ്പോർട്ട് തുറക്കുക.',
  };

  Future<
    ({
      AgentTools tools,
      String sister,
      List<String> confirmations,
      ScriptedBackend backend,
      AgentOutcome outcome,
    })
  >
  askLocalizedVault(
    String question, {
    bool wrongProfile = false,
    String action = 'vault_records',
    Map<String, dynamic> arguments = const {'operation': 'open'},
  }) async {
    final mother = store.addFamilyMember(
      name: 'Asha',
      relation: 'Mother',
      age: 53,
      condition: '',
      phone: '',
    );
    final sister = store.addFamilyMember(
      name: 'Asha',
      relation: 'Sister',
      age: 25,
      condition: '',
      phone: '',
    );
    final backend = ScriptedBackend([
      calls([
        (
          action,
          {...arguments, 'member_id': wrongProfile ? mother.id : sister.id},
        ),
      ]),
      {'answer': 'The record request was processed.', 'language_code': 'en-IN'},
    ]);
    final tools = AgentTools(store);
    final confirmations = <String>[];
    final outcome =
        await VoiceAgent(
          api: backend.api,
          tools: tools,
          confirm: (prompt) async {
            confirmations.add(prompt);
            return false;
          },
        ).ask(
          question: question,
          history: const [],
          languageCode: 'en-IN',
          now: store.now,
          userName: store.userName,
        );
    return (
      tools: tools,
      sister: sister.id,
      confirmations: confirmations,
      backend: backend,
      outcome: outcome,
    );
  }

  for (final request in localizedVaultRequests.entries) {
    test(
      'Vault resolves a ${request.key} same-name request without an extra prompt',
      () async {
        final result = await askLocalizedVault(request.value);
        expect(result.tools.vaultRequest?.patient, result.sister);
        expect(result.confirmations, isEmpty);
        expect(result.backend.sent.first['language_code'], 'en-IN');
        expect(result.outcome.languageCode, 'en-IN');
      },
    );
  }

  test('Vault rejects a localized same-name request when the returned profile conflicts', () async {
    final result = await askLocalizedVault(
      localizedVaultRequests['Hindi']!,
      wrongProfile: true,
    );
    expect(result.tools.vaultRequest, isNull);
    expect(result.confirmations, isEmpty);
    expect(
      result.backend.sent.last['messages'].last['content'],
      contains('Choose the exact patient profile.'),
    );
  });

  test('Vault rejects an ambiguous localized name when no relationship is specified', () async {
    final result = await askLocalizedVault('आशा की लैब रिपोर्ट खोलो।');
    expect(result.tools.vaultRequest, isNull);
    expect(result.confirmations, isEmpty);
    expect(
      result.backend.sent.last['messages'].last['content'],
      contains('Choose the exact patient profile.'),
    );
  });

  test(
    'Vault imports for the intended same-name profile from a Gujarati request',
    () async {
      final result = await askLocalizedVault(
        'મારી બહેન આશા માટે રિપોર્ટ આયાત કરો.',
        arguments: const {'operation': 'import'},
      );
      expect(result.tools.vaultRequest?.patient, result.sister);
      expect(result.tools.vaultRequest?.importing, isTrue);
      expect(result.confirmations, isEmpty);
      expect(store.medicalDocuments, isEmpty);
    },
  );

  for (final (question, source, expectedCamera) in <(String, String, bool?)>[
    ('मेरी बहन आशा का प्रिस्क्रिप्शन गैलरी से स्कैन करो।', 'camera', false),
    ('ਮੇਰੀ ਭੈਣ ਆਸ਼ਾ ਦਾ ਨੁਸਖ਼ਾ ਕੈਮਰੇ ਨਾਲ ਸਕੈਨ ਕਰੋ।', 'choose', true),
    ('मेरी बहन आशा का प्रिस्क्रिप्शन स्कैन करो।', 'camera', null),
    (
      'मेरी बहन आशा का प्रिस्क्रिप्शन गैलरी या कैमरे से स्कैन करो।',
      'camera',
      null,
    ),
  ]) {
    test(
      'scanner checks localized patient and image source for $question',
      () async {
        final result = await askLocalizedVault(
          question,
          action: 'start_scan',
          arguments: {'mode': 'prescription', 'source': source},
        );
        expect(result.tools.scannerRequest?.patient, result.sister);
        expect(result.tools.scannerRequest?.camera, expectedCamera);
        expect(result.confirmations, isEmpty);
        expect(store.medicalDocuments, isEmpty);
      },
    );
  }

  test('scanner does not open a picker when the localized profile and model ID conflict', () async {
    final result = await askLocalizedVault(
      'मेरी बहन आशा का प्रिस्क्रिप्शन कैमरे से स्कैन करो।',
      action: 'start_scan',
      arguments: const {'mode': 'prescription', 'source': 'camera'},
      wrongProfile: true,
    );
    expect(result.tools.scannerRequest, isNull);
    expect(result.confirmations, isEmpty);
    expect(store.medicalDocuments, isEmpty);
  });

  test(
    'sends a fresh snapshot of today and the medicines each round',
    () async {
      final dose = store.todaySchedule.firstWhere((d) => !d.isTaken);
      final backend = ScriptedBackend([
        calls([
          ('mark_dose', {'dose_id': dose.id, 'taken': true}),
        ]),
        answer('Done.'),
      ]);
      await ask(backend);

      Map<dynamic, dynamic> doseIn(Map<String, dynamic> sent) =>
          ((sent['snapshot'] as Map)['today_schedule'] as List)
              .cast<Map<dynamic, dynamic>>()
              .firstWhere((d) => d['id'] == dose.id);
      expect(doseIn(backend.sent[0])['taken'], isFalse);
      expect(
        doseIn(backend.sent[1])['taken'],
        isTrue,
      ); // after the confirmed change
      expect(
        (backend.sent[0]['snapshot'] as Map)['medicines'],
        hasLength(store.medicines.length),
      );
    },
  );

  test('reads, asks to confirm a change, runs it and answers', () async {
    final dose = store.todaySchedule.firstWhere((d) => !d.isTaken);
    final backend = ScriptedBackend([
      calls([('get_today_schedule', {})]),
      calls([
        ('mark_dose', {'dose_id': dose.id, 'taken': true}),
      ]),
      answer('Marked as taken.'),
    ]);
    final asked = <String>[];
    final out = await ask(backend, asked: asked);

    expect(out.answer, 'Marked as taken.');
    expect(
      store.todaySchedule.firstWhere((d) => d.id == dose.id).isTaken,
      isTrue,
    );
    expect(asked.single, contains(dose.medicineName));
    expect(out.actions.single, endsWith('(done)'));
    // the schedule went back to the model as a tool result, with the right call id
    final toolMsg = (backend.sent[1]['messages'] as List).last as Map;
    expect(toolMsg['role'], 'tool');
    expect(toolMsg['tool_call_id'], 'c0');
    expect(toolMsg['content'], contains(dose.id));
    expect(backend.sent.first['user_name'], 'Ayush');
  });

  test('saying no changes nothing and tells the model', () async {
    final dose = store.todaySchedule.firstWhere((d) => !d.isTaken);
    final backend = ScriptedBackend([
      calls([
        ('mark_dose', {'dose_id': dose.id, 'taken': true}),
      ]),
      answer('Okay, I left it.'),
    ]);
    final out = await ask(backend, confirmWith: false);
    expect(
      store.todaySchedule.firstWhere((d) => d.id == dose.id).isTaken,
      isFalse,
    );
    expect(out.actions.single, endsWith('(cancelled)'));
    final toolMsg = (backend.sent[1]['messages'] as List).last as Map;
    expect(toolMsg['content'], contains('cancelled'));
  });

  test(
    'an invalid change is reported to the model without asking the user',
    () async {
      final backend = ScriptedBackend([
        calls([
          (
            'add_medicine',
            {'name': 'Zinc', 'dosage': '50 mg'},
          ), // no form/time/...
        ]),
        answer('What time should I set?'),
      ]);
      final asked = <String>[];
      final before = store.medicines.length;
      final out = await ask(backend, asked: asked);
      expect(asked, isEmpty);
      expect(store.medicines.length, before);
      expect(out.answer, 'What time should I set?');
      final toolMsg = (backend.sent[1]['messages'] as List).last as Map;
      expect(toolMsg['content'], contains('ask the user'));
    },
  );

  test(
    'add a medicine exactly as said, refill, add family, open a screen',
    () async {
      final med = store.medicines.first;
      final stock = med.stockCount;
      final backend = ScriptedBackend([
        calls([
          (
            'add_medicine',
            {
              'name': 'Zinc',
              'dosage': '50 mg',
              'form': 'tablet',
              'quantity': 1,
              'timing': 'After food',
              'time': '20:30',
              'member_name': 'Ayush',
            },
          ),
          ('refill_medicine', {'medicine_id': med.id, 'amount': 10}),
          (
            'add_family_member',
            {
              'name': 'Asha',
              'relation': 'Mother',
              'age': 60,
              'condition': 'BP',
            },
          ),
          ('open_screen', {'screen': 'schedule'}),
        ]),
        answer('All done.'),
      ]);
      final tools = AgentTools(store);
      final out =
          await VoiceAgent(
            api: backend.api,
            tools: tools,
            confirm: (_) async => true,
          ).ask(
            question: 'q',
            history: const [],
            languageCode: 'en-IN',
            now: store.now,
            userName: 'Ayush',
          );
      final zinc = store.medicines.firstWhere((m) => m.name == 'Zinc');
      expect(zinc.dosage, '50 mg');
      final dose = store.todaySchedule.firstWhere(
        (d) => d.medicineId == zinc.id,
      );
      expect(dose.scheduledTime.hour, 20);
      expect(dose.scheduledTime.minute, 30);
      expect(med.stockCount, stock + 10);
      expect(store.familyMembers.any((m) => m.name == 'Asha'), isTrue);
      expect(store.selectedTab, 1);
      expect(tools.openedScreen, isTrue);
      expect(out.actions, hasLength(3)); // open_screen needs no confirmation
    },
  );

  test('read tools return the data the model needs', () {
    final tools = AgentTools(store);
    final schedule = tools.run('get_today_schedule', {}) as List;
    expect(schedule, hasLength(store.todaySchedule.length));
    expect(
      (schedule.first as Map).keys,
      containsAll(['id', 'time', 'medicine', 'taken']),
    );
    final meds = tools.run('get_medicines', {}) as List;
    expect((meds.first as Map)['pills_left'], store.medicines.first.stockCount);
    expect(tools.run('get_vitals', {}), isEmpty);
    expect(tools.run('get_family_members', {}), isNotEmpty);
    expect(tools.run('get_documents', {}), isEmpty);
    expect((tools.run('get_doctor_summary', {}) as Map)['summary'], isNotEmpty);
    expect(tools.run('delete_everything', {}), {
      'error': 'unknown action delete_everything',
    });
  });

  test('a previous backend can reject newer catalogs and still answer with version 2', () async {
    final versions = <int>[];
    final client = ApiClient(
      baseUrl: 'http://test',
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        versions.add(body['action_version'] as int);
        if (versions.last > 2) {
          return http.Response(
            jsonEncode({
              'detail': [
                {
                  'loc': ['body', 'action_version'],
                  'msg': 'Input should be 1 or 2',
                },
              ],
            }),
            422,
          );
        }
        return http.Response(jsonEncode(answer('Version 2 still works.')), 200);
      }),
    );
    final result = await AiApi(client).agentStep(
      messages: const [],
      languageCode: 'en-IN',
      now: store.now,
      userName: store.userName,
    );
    expect(versions, [8, 7, 6, 5, 4, 3, 2]);
    expect(result.answer, 'Version 2 still works.');
  });

  test(
    'a profile-wide voice update changes only that profile and is idempotent',
    () async {
      final mine = store.myDoses.where((d) => !d.isTaken).toList();
      final other = store.todaySchedule.firstWhere(
        (d) => d.assignedMemberId != store.thisPhoneProfile!.id,
      );
      final otherStatus = other.isTaken;
      final otherStock = store.medicineById(other.medicineId)!.stockCount;
      final firstStock = store.medicineById(mine.first.medicineId)!.stockCount;
      final args = {'scope': 'profile', 'taken': true};
      final backend = ScriptedBackend([
        calls([('set_doses_taken', args)]),
        calls([('set_doses_taken', args)]),
        answer('Done.'),
      ]);
      final prompts = <String>[];
      await ask(
        backend,
        question: 'Mark all my doses today as taken.',
        asked: prompts,
      );
      expect(prompts, isEmpty);
      expect(mine.every((d) => d.isTaken), isTrue);
      expect(other.isTaken, otherStatus);
      expect(store.medicineById(other.medicineId)!.stockCount, otherStock);
      expect(
        store.medicineById(mine.first.medicineId)!.stockCount,
        firstStock - mine.first.quantityPerDose(),
      );
      final firstResult = (backend.sent[1]['messages'] as List).last as Map;
      final secondResult = (backend.sent[2]['messages'] as List).last as Map;
      expect(
        jsonDecode(firstResult['content'] as String)['changed'],
        mine.length,
      );
      expect(jsonDecode(secondResult['content'] as String)['changed'], 0);
    },
  );

  test(
    'same-name profiles require the relationship for a direct dose update',
    () async {
      for (final relation in ['Mother', 'Sister']) {
        store.addFamilyMember(
          name: 'Asha',
          relation: relation,
          age: 40,
          condition: 'General',
          phone: '',
        );
        final member = store.familyMembers.last;
        store.addScheduledMedicine(
          name: 'SampleMed',
          dosage: '10 mg',
          form: MedicineForm.tablet,
          quantity: 1,
          timing: MealTiming.afterFood,
          times: [store.now],
          memberName: member.name,
          memberId: member.id,
        );
      }
      final mother = store.familyMembers.firstWhere(
        (m) => m.name == 'Asha' && m.relation == 'Mother',
      );
      final sister = store.familyMembers.firstWhere(
        (m) => m.name == 'Asha' && m.relation == 'Sister',
      );
      final mothersDose = store.todaySchedule.firstWhere(
        (d) => d.assignedMemberId == mother.id,
      );
      final sistersDose = store.todaySchedule.firstWhere(
        (d) => d.assignedMemberId == sister.id,
      );
      final args = {
        'scope': 'dose',
        'taken': true,
        'member_id': mother.id,
        'dose_id': mothersDose.id,
      };
      final prompts = <String>[];
      await ask(
        ScriptedBackend([
          calls([('set_doses_taken', args)]),
          answer('Pending.'),
        ]),
        question: 'Mark Asha’s SampleMed as taken.',
        confirmWith: false,
        asked: prompts,
      );
      expect(prompts.single, contains('Mother'));
      expect(mothersDose.isTaken, isFalse);
      final picksWrongProfile = ScriptedBackend([
        calls([
          (
            'set_doses_taken',
            {...args, 'member_id': sister.id, 'dose_id': sistersDose.id},
          ),
        ]),
        calls([('set_doses_taken', args)]),
        answer('Done.'),
      ]);
      await ask(
        picksWrongProfile,
        question: 'Mark SampleMed as taken for Asha my mother.',
        asked: prompts,
      );
      final correction =
          (picksWrongProfile.sent[1]['messages'] as List).last as Map;
      expect(
        jsonDecode(correction['content'] as String)['member_id'],
        mother.id,
      );
      expect(prompts, hasLength(1));
      expect(mothersDose.isTaken, isTrue);
      expect(sistersDose.isTaken, isFalse);
      final tools = AgentTools(store);
      expect(
        tools.run('set_doses_taken', {...args, 'dose_id': sistersDose.id}),
        contains('error'),
      );
      expect(sistersDose.isTaken, isFalse);

      store.linkThisPhoneProfile(sister);
      final ownRequest = ScriptedBackend([
        calls([('set_doses_taken', args)]),
        calls([
          (
            'set_doses_taken',
            {...args, 'member_id': sister.id, 'dose_id': sistersDose.id},
          ),
        ]),
        answer('Done.'),
      ]);
      await ask(
        ownRequest,
        question: 'Mark my 2:07 PM SampleMed as taken.',
        asked: prompts,
      );
      final ownCorrection =
          (ownRequest.sent[1]['messages'] as List).last as Map;
      expect(
        jsonDecode(ownCorrection['content'] as String)['member_id'],
        sister.id,
      );
      expect(ownRequest.sent.first['snapshot']['active_profile_id'], sister.id);
      expect(prompts, hasLength(1));
      expect(sistersDose.isTaken, isTrue);

      expect(
        tools.directlyAuthorized('set_doses_taken', {
          ...args,
          'member_id': sister.id,
          'dose_id': sistersDose.id,
          'taken': false,
        }, 'Mark my uncle’s SampleMed as not taken.'),
        isFalse,
      );
    },
  );

  test(
    'stock refill runs once for the right profile and removal asks first',
    () async {
      final med = store.medicines.firstWhere(
        (m) => store.medicineBelongsTo(m, store.thisPhoneProfile!.id),
      );
      final stock = med.stockCount;
      final refill = {
        'medicine_id': med.id,
        'amount': 8,
        'stock_before': stock,
      };
      final backend = ScriptedBackend([
        calls([('refill_medicine', refill)]),
        calls([
          ('refill_medicine', {...refill, 'stock_before': stock + 8}),
        ]),
        answer('Stock updated.'),
      ]);
      final prompts = <String>[];
      await ask(
        backend,
        question: 'Refill my ${med.name} stock by 8 tablets.',
        asked: prompts,
      );
      expect(prompts, isEmpty);
      expect(med.stockCount, stock + 8);
      final remove = {'medicine_id': med.id};
      await ask(
        ScriptedBackend([
          calls([('remove_medicine', remove)]),
          answer('Kept.'),
        ]),
        question: 'Remove ${med.name} from my app.',
        confirmWith: false,
        asked: prompts,
      );
      expect(prompts.single, contains('reminders'));
      expect(store.medicineById(med.id), same(med));
      await ask(
        ScriptedBackend([
          calls([('remove_medicine', remove)]),
          answer('Removed.'),
        ]),
        question: 'Remove ${med.name} from my app.',
        asked: prompts,
      );
      expect(store.medicineById(med.id), isNull);
      expect(store.todaySchedule.any((d) => d.medicineId == med.id), isFalse);
    },
  );

  test('stops after the round limit', () async {
    final backend = ScriptedBackend([
      for (var i = 0; i < 5; i++) calls([('get_medicines', {})]),
    ]);
    final out = await ask(backend);
    expect(backend.sent, hasLength(5));
    expect(out.answer, contains('could not finish'));
  });

  const doseArgs = {
    'name': 'Syndopa',
    'dosage': '110 mg',
    'form': 'tablet',
    'quantity': 1,
    'timing': 'After food',
    'times': ['08:00', '20:00'],
  };
  const doseCommand =
      'Schedule Syndopa 110 mg, one tablet after food at 8 AM and 8 PM every day';

  test('a complete spoken schedule saves both times without another prompt and deduplicates retries', () async {
    final backend = ScriptedBackend([
      calls([('add_medicine', doseArgs)]),
      calls([('add_medicine', doseArgs)]),
      answer('Scheduled both daily times.'),
    ]);
    final prompts = <String>[];
    await ask(backend, question: doseCommand, asked: prompts);
    expect(prompts, isEmpty);
    expect(backend.sent.first['action_version'], 8);
    final med = store.medicines.where((m) => m.name == 'Syndopa').single;
    expect(med.assignedMemberId, store.thisPhoneProfile?.id);
    expect(
      store.todaySchedule
          .where((d) => d.medicineId == med.id)
          .map((d) => d.scheduledTime.hour),
      [8, 20],
    );
    expect(
      (backend.sent.last['messages'] as List).last['content'],
      contains('already scheduled'),
    );
  });

  test(
    'a transcript beginning with Schedules can save a complete command',
    () async {
      final backend = ScriptedBackend([
        calls([('add_medicine', doseArgs)]),
        answer('Scheduled both daily times.'),
      ]);
      final prompts = <String>[];
      await ask(
        backend,
        question: 'Schedules Syndopa 110 milligrams, one tablet after food at 8 AM and 8 PM daily.',
        asked: prompts,
        confirmWith: false,
      );
      expect(prompts, isEmpty);
      final medicine = store.medicines.singleWhere((m) => m.name == 'Syndopa');
      expect(
        store.todaySchedule
            .where((dose) => dose.medicineId == medicine.id)
            .map((dose) => dose.scheduledTime.hour),
        [8, 20],
      );
    },
  );

  test(
    'a sentence describing someone who schedules a medicine still needs review',
    () async {
      final backend = ScriptedBackend([
        calls([('add_medicine', doseArgs)]),
        answer('No schedule was changed.'),
      ]);
      final prompts = <String>[];
      await ask(
        backend,
        question: 'She schedules Syndopa 110 mg, one tablet after food at 8 AM and 8 PM daily.',
        asked: prompts,
        confirmWith: false,
      );
      expect(prompts, hasLength(1));
      expect(store.medicines.any((m) => m.name == 'Syndopa'), isFalse);
    },
  );

  test('a changed strength cannot be silently scheduled', () async {
    final backend = ScriptedBackend([
      calls([
        ('add_medicine', {...doseArgs, 'dosage': '10 mg'}),
      ]),
      answer('No change made.'),
    ]);
    final prompts = <String>[];
    await ask(
      backend,
      question: doseCommand,
      confirmWith: false,
      asked: prompts,
    );
    expect(prompts.single, contains('10 mg'));
    expect(store.medicines.any((m) => m.name == 'Syndopa'), isFalse);
  });

  test(
    'a complete Hindi request schedules directly with English replies',
    () async {
      final backend = ScriptedBackend([
        calls([
          ('add_medicine', {...doseArgs, 'name': 'सिंडोपा'}),
        ]),
        answer('I scheduled both daily times.'),
      ]);
      final prompts = <String>[];
      await ask(
        backend,
        question: 'सिंडोपा ११० मिलीग्राम, एक गोली खाने के बाद सुबह ८ बजे और शाम ८ बजे रोज़ शेड्यूल करो।',
        asked: prompts,
      );
      expect(prompts, isEmpty);
      expect(backend.sent.first['language_code'], 'en-IN');
      final med = store.medicines.where((m) => m.name == 'सिंडोपा').single;
      expect(
        store.todaySchedule
            .where((d) => d.medicineId == med.id)
            .map((d) => d.scheduledTime.hour),
        [8, 20],
      );
    },
  );

  for (final (language, instruction) in const [
    (
      'Bengali',
      'Syndopa 110 mg এক ট্যাবলেট খাওয়ার পরে সকাল ৮ এবং সন্ধ্যা ৮ টায় নির্ধারণ করো।',
    ),
    (
      'Gujarati',
      'Syndopa 110 mg એક ટેબ્લેટ જમ્યા પછી સવારે ૮ અને સાંજે ૮ વાગ્યે ઉમેરો.',
    ),
    (
      'Kannada',
      'Syndopa 110 mg ಒಂದು ಟ್ಯಾಬ್ಲೆಟ್ ಊಟದ ನಂತರ ಬೆಳಿಗ್ಗೆ ೮ ಮತ್ತು ಸಂಜೆ ೮ ಗಂಟೆಗೆ ಸೇರಿಸಿ.',
    ),
    (
      'Malayalam',
      'Syndopa 110 mg ഒരു ടാബ്‌ലെറ്റ് ഭക്ഷണത്തിന് ശേഷം രാവിലെ ൮ നും വൈകുന്നേരം ൮ നും സമയം നിശ്ചയിക്കുക.',
    ),
    (
      'Marathi',
      'Syndopa 110 mg एक टॅब्लेट जेवणानंतर सकाळ ८ आणि संध्याकाळ ८ वाजता जोड.',
    ),
    (
      'Punjabi',
      'Syndopa 110 mg ਇੱਕ ਟੈਬਲੇਟ ਭੋਜਨ ਤੋਂ ਬਾਅਦ ਸਵੇਰ ੮ ਅਤੇ ਸ਼ਾਮ ੮ ਵਜੇ ਸ਼ਾਮਲ ਕਰੋ।',
    ),
    (
      'Tamil',
      'Syndopa 110 mg ஒரு மாத்திரை சாப்பிட்ட பிறகு காலை ௮ மற்றும் மாலை ௮ மணிக்கு சேர்க்கவும்.',
    ),
    (
      'Telugu',
      'Syndopa 110 mg ఒక టాబ్లెట్ భోజనం తర్వాత ఉదయం ౮ మరియు సాయంత్రం ౮ గంటలకు షెడ్యూల్ చేయండి.',
    ),
  ]) {
    test('$language schedule details work with English replies', () async {
      final backend = ScriptedBackend([
        calls([('add_medicine', doseArgs)]),
        answer('I scheduled both daily times.'),
      ]);
      final prompts = <String>[];
      await ask(backend, question: instruction, asked: prompts);
      expect(prompts, isEmpty);
      final med = store.medicines.where((m) => m.name == 'Syndopa').single;
      expect(
        store.todaySchedule
            .where((d) => d.medicineId == med.id)
            .map((d) => d.scheduledTime.hour),
        [8, 20],
      );
    });
  }

  test(
    'a contradictory day part or partial strength cannot bypass confirmation',
    () async {
      final backend = ScriptedBackend([
        calls([
          (
            'add_medicine',
            {
              ...doseArgs,
              'times': ['08:00'],
            },
          ),
        ]),
        answer('No schedule was changed.'),
      ]);
      final prompts = <String>[];
      await ask(
        backend,
        question: 'Schedule Syndopa 110 mg, one tablet after food, morning 08:00 PM daily.',
        confirmWith: false,
        asked: prompts,
      );
      expect(prompts, hasLength(1));
      expect(store.medicines.any((m) => m.name == 'Syndopa'), isFalse);

      final partial = ScriptedBackend([
        calls([
          ('add_medicine', {...doseArgs, 'dosage': '10 mg'}),
        ]),
        answer('No schedule was changed.'),
      ]);
      prompts.clear();
      await ask(
        partial,
        question: 'Schedule Syndopa 1.10 mg, one tablet after food at 8 AM and 8 PM daily.',
        confirmWith: false,
        asked: prompts,
      );
      expect(prompts, hasLength(1));
      expect(store.medicines.any((m) => m.name == 'Syndopa'), isFalse);
    },
  );

  test(
    'a schedule with conflicting quantities or meal instructions needs review',
    () async {
      for (final secondDose in [
        'two tablets after food',
        'one tablet before food',
      ]) {
        final backend = ScriptedBackend([
          calls([('add_medicine', doseArgs)]),
          answer('No schedule was changed.'),
        ]);
        final prompts = <String>[];
        await ask(
          backend,
          question:
              'Schedule Syndopa 110 mg daily, one tablet after food at 8 AM '
              'and $secondDose at 8 PM.',
          confirmWith: false,
          asked: prompts,
        );
        expect(prompts, hasLength(1), reason: secondDose);
        expect(store.medicines.any((m) => m.name == 'Syndopa'), isFalse);
      }
    },
  );

  test(
    'closing the voice turn during confirmation prevents a late write',
    () async {
      final backend = ScriptedBackend([
        calls([('add_medicine', doseArgs)]),
      ]);
      final reached = Completer<void>();
      final decision = Completer<bool>();
      var active = true;
      final pending =
          VoiceAgent(
            api: backend.api,
            tools: AgentTools(store),
            confirm: (_) {
              reached.complete();
              return decision.future;
            },
          ).ask(
            question: 'Schedule Syndopa',
            history: const [],
            languageCode: 'en-IN',
            now: store.now,
            userName: store.userName,
            isCurrent: () => active,
          );
      await reached.future;
      active = false;
      decision.complete(true);
      await pending;
      expect(store.medicines.any((m) => m.name == 'Syndopa'), isFalse);
    },
  );

  test('an emergency answer from the server is passed through', () async {
    final backend = ScriptedBackend([
      {'answer': 'Please call 112 now.', 'is_emergency': true},
    ]);
    final out = await ask(backend);
    expect(out.isEmergency, isTrue);
  });
}
