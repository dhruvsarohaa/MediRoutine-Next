import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/sync/sync_service.dart';
import 'package:mediroutine/features/voice/agent/agent_tools.dart';
import 'package:mediroutine/features/voice/agent/direct_voice_request.dart';
import 'package:mediroutine/features/voice/agent/voice_agent.dart';
import 'package:mediroutine/models/app_language.dart';
import 'package:mediroutine/models/family_member.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';
import 'voice_agent_test.dart' show ScriptedBackend, answer, calls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  late AgentTools tools;
  late FamilyMember mother;
  late FamilyMember sister;
  late List<String> confirmations;
  late bool accept;
  late bool current;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance())
      ..load(includeDemoData: true);
    tools = AgentTools(store);
    mother = store.addFamilyMember(
      name: 'Asha',
      relation: 'Mother',
      age: 55,
      condition: '',
      phone: '5555501001',
    );
    sister = store.addFamilyMember(
      name: 'Asha',
      relation: 'Sister',
      age: 27,
      condition: '',
      phone: '5555501002',
    );
    confirmations = [];
    accept = true;
    current = true;
  });

  FamilyMember? findMember(String id) =>
      store.familyMembers.where((member) => member.id == id).firstOrNull;

  Future<bool> confirm(String prompt) async {
    confirmations.add(prompt);
    return accept;
  }

  Future<Map<String, Object?>> act(
    String tool,
    Map<String, dynamic> args,
    String question,
  ) => tools.runFamilyAction(
    tool,
    args,
    question: question,
    confirm: confirm,
    isCurrent: () => current,
  );

  Future<AgentOutcome> ask(String question, ScriptedBackend backend) =>
      VoiceAgent(api: backend.api, tools: tools, confirm: confirm).ask(
        question: question,
        history: const [],
        languageCode: store.currentLanguage.code,
        now: store.now,
        userName: store.userName,
        isCurrent: () => current,
      );

  test(
    'changes only the explicitly named same-name profile and persists it',
    () async {
      final backend = ScriptedBackend([]);
      final result = await ask(
        'Change my sister Asha’s name to Anika.',
        backend,
      );
      expect(result.answer, 'Done');
      expect(backend.sent, isEmpty);
      expect(findMember(mother.id)?.name, 'Asha');
      expect(findMember(sister.id)?.name, 'Anika');
      expect(confirmations.single, contains('Sister'));
      final reloaded = AppStore(await SharedPreferences.getInstance())..load();
      expect(
        reloaded.familyMembers.singleWhere((m) => m.id == sister.id).name,
        'Anika',
      );
    },
  );

  test('rejects an ambiguous name, a conflicting ID, and a field that was not spoken', () async {
    expect(
      await act('family_profile', {
        'operation': 'remove',
        'member_id': sister.id,
      }, 'Remove Asha’s family profile'),
      contains('error'),
    );
    expect(
      await act('family_profile', {
        'operation': 'edit',
        'member_id': mother.id,
        'name': 'Anika',
      }, 'Change my sister Asha’s name to Anika'),
      contains('error'),
    );
    expect(
      await act('family_profile', {
        'operation': 'edit',
        'member_id': sister.id,
        'phone': '5555501999',
      }, 'Change my sister Asha’s phone to 5555501234'),
      contains('error'),
    );
    expect(confirmations, isEmpty);
    expect(findMember(sister.id)?.phoneNumber, '5555501002');
  });

  test('closing the turn or declining removal leaves the selected profile in place', () async {
    accept = false;
    await ask(
      'Remove the family profile for my sister Asha.',
      ScriptedBackend([]),
    );
    expect(findMember(sister.id), isNotNull);
    final result = await tools.runFamilyAction(
      'family_profile',
      {'operation': 'remove'},
      question: 'Remove the family profile for my sister Asha',
      isCurrent: () => current,
      confirm: (_) async {
        current = false;
        return true;
      },
    );
    expect(result['status'], 'cancelled');
    expect(findMember(sister.id), isNotNull);
    expect(findMember(mother.id), isNotNull);
  });

  test('confirmed removal deletes only the selected stable ID', () async {
    await ask(
      'Remove the family profile for my sister Asha.',
      ScriptedBackend([]),
    );
    expect(findMember(sister.id), isNull);
    expect(findMember(mother.id), isNotNull);
    expect(confirmations.single, contains('Sister'));
  });

  test('uses the selected language for a confirmed profile change', () async {
    store.currentLanguage = AppLanguage.hindi;
    final backend = ScriptedBackend([
      calls([
        ('family_profile', {'operation': 'remove', 'member_id': sister.id}),
      ]),
      answer('प्रोफ़ाइल हटा दी गई।'),
    ]);
    await ask('मेरी बहन Asha की पारिवारिक प्रोफ़ाइल हटाओ।', backend);
    expect(confirmations.single, contains('पारिवारिक प्रोफ़ाइल हटाएँ?'));
    expect(findMember(sister.id), isNull);
    expect(findMember(mother.id), isNotNull);
  });

  test('links an eligible phone to the exact profile and preserves the existing link on retry', () async {
    final sync = FakeSyncService(FakeCloud());
    await store.attachSync(sync);
    await sync.createFamily({});
    await ask('Link this phone to my sister Asha.', ScriptedBackend([]));
    expect(store.thisPhoneProfile?.id, sister.id);
    await ask('Link this phone to my mother Asha.', ScriptedBackend([]));
    expect(store.thisPhoneProfile?.id, sister.id);
    expect(confirmations, hasLength(1));
  });

  test(
    'updates personal account contact details without altering another profile',
    () async {
      final owner = store.thisPhoneProfile!.id;
      await ask('Set my phone number to +91 55555 50123.', ScriptedBackend([]));
      await ask('Update my email to person@example.test.', ScriptedBackend([]));
      expect(store.userEmail, 'person@example.test');
      expect(store.userPhone, '+91 55555 50123');
      expect(store.thisPhoneProfile?.id, owner);
      expect(findMember(owner)?.phoneNumber, '+91 55555 50123');
      expect(findMember(sister.id)?.phoneNumber, '5555501002');
      expect(
        await act('account_details', {
          'operation': 'update',
          'name': 'Anika',
        }, 'Change my sister Asha’s name to Anika'),
        contains('error'),
      );
    },
  );

  test('the photo picker and viewer are scoped to the named profile', () async {
    await ask(
      'Change the profile photo for my sister Asha.',
      ScriptedBackend([]),
    );
    expect(tools.familyRequest?.panel, FamilyVoicePanel.pickPhoto);
    expect(tools.familyRequest?.memberId, sister.id);
    final result = await act('family_profile', {
      'operation': 'view_photo',
      'member_id': mother.id,
    }, 'Show my mother Asha’s profile photo');
    expect(result, contains('error'));
    expect(confirmations, isEmpty);
  });

  test('Family Sync keeps the invite on the phone while a localized request goes through the model', () async {
    const code = 'ABCD-EFGH';
    const question = 'परिवार में शामिल हो जाओ, कोड $code';
    final backend = ScriptedBackend([
      calls([
        ('family_sync', {'operation': 'join'}),
      ]),
      answer('Opening Family Sync.'),
    ]);
    await ask(question, backend);
    expect(tools.familyRequest?.syncEntry, FamilySyncEntry.join);
    expect(tools.familyRequest?.inviteCode, normalizeFamilyCode(code));
    expect(backend.sent.toString(), isNot(contains(code)));
    expect(redactFamilyInvite(question), contains('[code]'));
    expect(store.sync.familyCode, isNull);
  });
}
