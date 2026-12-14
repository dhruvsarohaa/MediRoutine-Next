part of 'agent_tools.dart';

enum FamilyVoicePanel { sync, profile, edit, add, photo, pickPhoto }

typedef FamilyVoiceRequest = ({
  FamilyVoicePanel panel,
  String? family,
  String? memberId,
  FamilySyncEntry syncEntry,
  String? inviteCode,
});

extension FamilyVoiceActions on AgentTools {
  bool isFamilyAction(String name) =>
      const {'family_profile', 'family_sync', 'account_details'}.contains(name);

  ({String name, Map<String, dynamic> arguments})? localFamilyAction(
    String question,
  ) {
    final text = question.trim().replaceFirst(
      RegExp(r'^(?:(?:please|can you|could you)\s+)+', caseSensitive: false),
      '',
    );
    final lower = text.toLowerCase();
    if (_negativeFamilyCommand.hasMatch(lower)) return null;
    final sync = switch (lower) {
      _
          when RegExp(r'^(?:create|start) (?:a |my |new |a new )?family\b')
              .hasMatch(lower) =>
        'create',
      _
          when RegExp(r'^join (?:a |my |an existing )?family\b')
              .hasMatch(lower) =>
        'join',
      _ when RegExp(r'^leave (?:my |the |this )?family\b').hasMatch(lower) =>
        'leave',
      _
          when RegExp(
            r'^(?:open|show|view) (?:my )?family (?:sync|(?:invite )?code)\b',
          ).hasMatch(lower) =>
        'view',
      _ => null,
    };
    if (sync != null) {
      return (name: 'family_sync', arguments: {'operation': sync});
    }

    final account = RegExp(
      r'^(?:change|update|set)\s+my\s+(name|email(?: address)?|phone(?: number)?|age)\s+to\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (account != null) {
      final field = account[1]!.toLowerCase().split(' ').first;
      final value = account[2]!.trim().replaceFirst(RegExp(r'[.!?]$'), '');
      return (
        name: 'account_details',
        arguments: {'operation': 'update', field: value},
      );
    }
    final memberEdit = RegExp(
      r'^(?:change|update|set|edit)\s+(.+?)\s+(name|phone(?: number)?|age|condition|notes)\s+to\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (memberEdit != null &&
        (refersToAnotherPerson(memberEdit[1]!) ||
            store.familyMembers.any(
              (member) => mentionsProfile(memberEdit[1]!, member.name),
            ))) {
      return (
        name: 'family_profile',
        arguments: {
          'operation': 'edit',
          memberEdit[2]!.toLowerCase().split(' ').first: memberEdit[3]!
              .trim()
              .replaceFirst(RegExp(r'[.!?]$'), ''),
        },
      );
    }
    if (RegExp(r'^(?:open|show|view) (?:my )?account(?: details)?[.?!]?$')
        .hasMatch(lower)) {
      return (name: 'account_details', arguments: {'operation': 'view'});
    }
    if (RegExp(r'^add (?:a |new |a new )?family (?:member|profile)[.!?]?$')
        .hasMatch(lower)) {
      return (name: 'family_profile', arguments: {'operation': 'add'});
    }
    final photo = RegExp(
      r'\b(?:(?:my (?:profile )?|profile )(?:photo|picture)|(?:photo|picture) for)\b',
    ).hasMatch(lower);
    final profile = RegExp(r'\b(?:family member|profile)\b').hasMatch(lower);
    final operation = switch (lower) {
      _ when RegExp(r'^link this (?:phone|device) to\b').hasMatch(lower) =>
        'link',
      _ when photo && RegExp(r'^(?:open|show|view)\b').hasMatch(lower) =>
        'view_photo',
      _
          when photo &&
              RegExp(r'^(?:add|change|pick|update)\b').hasMatch(lower) =>
        'pick_photo',
      _ when photo && RegExp(r'^(?:remove|delete)\b').hasMatch(lower) =>
        'remove_photo',
      _ when profile && RegExp(r'^(?:open|show|view)\b').hasMatch(lower) =>
        'view',
      _
          when profile &&
              RegExp(r'^edit\b').hasMatch(lower) &&
              !lower.contains(' to ') =>
        'edit',
      _ when profile && RegExp(r'^(?:remove|delete)\b').hasMatch(lower) =>
        'remove',
      _ => null,
    };
    if (operation == null) return null;
    return (name: 'family_profile', arguments: {'operation': operation});
  }

  Future<Map<String, Object?>> runFamilyAction(
    String tool,
    Map<String, dynamic> arguments, {
    required String question,
    required Future<bool> Function(String) confirm,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || _negativeFamilyCommand.hasMatch(question)) {
      return {'status': 'cancelled'};
    }
    final operation = AgentTools._text(arguments['operation']);
    final family = store.sync.familyCode;
    bool inScope() => isCurrent() && store.sync.familyCode == family;

    switch (tool) {
      case 'family_sync':
        final entry = FamilySyncEntry.values
            .where((entry) => entry.name == operation)
            .firstOrNull;
        if (entry == null) return {'error': 'Unknown Family Sync action.'};
        if (entry == FamilySyncEntry.join && family != null) {
          return {'error': 'Leave the current family before joining another.'};
        }
        if (entry == FamilySyncEntry.leave && family == null) {
          return {'error': 'This phone is not in a family.'};
        }
        if (entry == FamilySyncEntry.create &&
            family == null &&
            !await confirm(
              'Create a family and upload this phone’s shared data to Family Sync?',
            )) {
          return {'status': 'cancelled'};
        }
        if (!inScope()) return {'status': 'cancelled'};
        return _presentFamily(
          FamilyVoicePanel.sync,
          family,
          syncEntry: entry == FamilySyncEntry.create && family != null
              ? FamilySyncEntry.view
              : entry,
          inviteCode: entry == FamilySyncEntry.join
              ? familyInviteInRequest(question)
              : null,
        );
      case 'account_details':
        return _runAccountDetails(
          operation,
          arguments,
          question,
          confirm,
          inScope,
        );
      case 'family_profile':
        return _runFamilyProfile(
          operation,
          arguments,
          question,
          confirm,
          inScope,
          family,
        );
    }
    return {'error': 'Unknown Family and Account action.'};
  }

  Future<Map<String, Object?>> _runFamilyProfile(
    String operation,
    Map<String, dynamic> arguments,
    String question,
    Future<bool> Function(String) confirm,
    bool Function() inScope,
    String? family,
  ) async {
    final fields = _familyFields(arguments, const {
      'name',
      'phone',
      'age',
      'condition',
      'notes',
    });
    if (operation == 'add') return _presentFamily(FamilyVoicePanel.add, family);
    final targetQuestion = operation == 'edit' && fields.isNotEmpty
        ? question.split(RegExp(r'\s+to\s+', caseSensitive: false)).first
        : question;
    final target = await _vaultPatient(
      arguments,
      targetQuestion,
      confirm,
      inScope,
      verifyLocalizedProfile: true,
    );
    if (!inScope()) return {'status': 'cancelled'};
    if (target == null ||
        (!target.$2 &&
            !RegExp(
              r'\bmy (?:family )?profile\b|\bmy (?:profile )?(?:photo|picture)\b',
              caseSensitive: false,
            ).hasMatch(question))) {
      return {'error': 'Choose the exact patient profile.'};
    }
    final id = target.$1;
    FamilyMember? current() =>
        store.familyMembers.where((member) => member.id == id).firstOrNull;
    final member = current();
    if (member == null) return {'error': 'Choose the exact patient profile.'};
    final label = store.memberPickerLabel(member);
    switch (operation) {
      case 'view':
        return _presentFamily(FamilyVoicePanel.profile, family, memberId: id);
      case 'view_photo':
        if (member.photo == null) {
          return {'error': 'This profile has no photo.'};
        }
        return _presentFamily(FamilyVoicePanel.photo, family, memberId: id);
      case 'pick_photo':
        return _presentFamily(FamilyVoicePanel.pickPhoto, family, memberId: id);
      case 'edit' when fields.isEmpty:
        return _presentFamily(FamilyVoicePanel.edit, family, memberId: id);
    }

    final prompt = switch (operation) {
      'edit' when _validFamilyFields(fields, question) =>
        'Save ${_describeFamilyFields(fields)} for $label?',
      'link' when family != null && !store.hasLinkedProfile =>
        'Use $label as this phone’s profile?',
      'remove' => 'Remove the family profile for $label?',
      'remove_photo' when member.photo != null =>
        'Remove the profile photo for $label?',
      _ => null,
    };
    if (prompt == null) {
      return {
        'error': switch (operation) {
          'edit' => 'Say the exact new profile details.',
          'link' => 'This phone cannot link to another profile in its current Family Sync setup.',
          'remove_photo' => 'This profile has no photo.',
          _ => 'Unknown family profile action.',
        },
      };
    }
    if (!await confirm(prompt) || !inScope()) return {'status': 'cancelled'};
    final latest = current();
    if (latest == null || store.memberPickerLabel(latest) != label) {
      return {'status': 'cancelled'};
    }

    switch (operation) {
      case 'edit':
        store.updateFamilyMember(
          FamilyMember.fromJson(latest.toJson())
            ..name = fields['name'] ?? latest.name
            ..phoneNumber = fields['phone'] ?? latest.phoneNumber
            ..age = int.tryParse(fields['age'] ?? '') ?? latest.age
            ..primaryCondition = fields['condition'] ?? latest.primaryCondition
            ..notes = fields['notes'] ?? latest.notes,
        );
      case 'link':
        if (store.hasLinkedProfile) return {'status': 'cancelled'};
        store.linkThisPhoneProfile(latest);
      case 'remove':
        store.deleteFamilyMember(id);
      case 'remove_photo':
        store.setFamilyProfilePhoto(id, null);
    }
    return {'status': 'done'};
  }

  String _describeFamilyFields(Map<String, String> fields) => fields.entries
      .map((entry) {
        final label = switch (entry.key) {
          'name' => 'Name',
          'email' => 'Email',
          'phone' => 'Phone Number',
          'age' => 'Age',
          'condition' => 'Primary Condition',
          'notes' => 'Medical Notes',
          _ => entry.key,
        };
        return '${LanguageManager.translate(label, store.currentLanguage)} ${entry.value}';
      })
      .join(', ');

  Future<Map<String, Object?>> _runAccountDetails(
    String operation,
    Map<String, dynamic> arguments,
    String question,
    Future<bool> Function(String) confirm,
    bool Function() inScope,
  ) async {
    if (operation == 'view') {
      store.selectedTab = AgentTools._tabs['profile']!;
      openedScreen = true;
      return {'status': 'opening the account profile'};
    }
    final fields = _familyFields(arguments, const {
      'name',
      'email',
      'phone',
      'age',
    });
    if (operation != 'update' ||
        fields.isEmpty ||
        !_validFamilyFields(fields, question)) {
      return {'error': 'Say the exact new account details.'};
    }
    final subject = question
        .split(RegExp(r'\s+to\s+', caseSensitive: false))
        .first;
    try {
      await loadMedicineEvidence(subject);
    } on Object {
      // Exact English references are still checked if a locale asset is unavailable.
    }
    if (!inScope()) return {'status': 'cancelled'};
    if (refersToAnotherPerson(subject) ||
        store.familyMembers.any(
          (member) =>
              !store.isThisPhone(member) &&
              (mentionsProfile(subject, member.name) ||
                  mentionsLocalizedVaultRelation(subject, member.relation)),
        )) {
      return {'error': 'Choose the exact patient profile.'};
    }
    final owner = store.thisPhoneProfile?.id;
    if (!await confirm(
          'Save ${_describeFamilyFields(fields)} for this account?',
        ) ||
        !inScope() ||
        owner != store.thisPhoneProfile?.id) {
      return {'status': 'cancelled'};
    }
    store.saveAccountDetails(
      name: fields['name'],
      email: fields['email'],
      phone: fields['phone'],
      age: int.tryParse(fields['age'] ?? ''),
    );
    return {'status': 'done'};
  }

  Map<String, Object?> _presentFamily(
    FamilyVoicePanel panel,
    String? family, {
    String? memberId,
    FamilySyncEntry syncEntry = FamilySyncEntry.view,
    String? inviteCode,
  }) {
    familyRequest = (
      panel: panel,
      family: family,
      memberId: memberId,
      syncEntry: syncEntry,
      inviteCode: inviteCode,
    );
    openSheet = 'family_action';
    return {'status': 'opening the requested family screen'};
  }
}

final _negativeFamilyCommand = RegExp(
  r"\b(?:do not|don.t|never)\b|मत करो|नहीं करना",
  caseSensitive: false,
);

Map<String, String> _familyFields(
  Map<String, dynamic> arguments,
  Set<String> keys,
) => {
  for (final key in keys)
    if (arguments[key] != null) key: arguments[key].toString().trim(),
};

bool _validFamilyFields(Map<String, String> fields, String question) =>
    fields.entries.every((entry) {
      final value = entry.value;
      if (value.isEmpty || value.length > 180) return false;
      if (entry.key == 'phone') {
        final digits = value.replaceAll(RegExp(r'\D'), '');
        return RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(value) &&
            digits.length >= 7 &&
            mentionsPhoneNumber(question, value);
      }
      if (entry.key == 'email') {
        final email = RegExp.escape(value);
        return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value) &&
            RegExp(
              '(?<![\\w@.+-])$email(?![\\w@+-]|\\.\\w)',
              caseSensitive: false,
            ).hasMatch(question);
      }
      if (entry.key == 'age') {
        final age = int.tryParse(value);
        if (age == null || age < 0 || age > 120) return false;
      }
      return mentionsProfile(question, value) ||
          mentionsLocalizedVaultName(question, value);
    });
