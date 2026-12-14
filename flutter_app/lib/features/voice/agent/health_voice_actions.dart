part of 'agent_tools.dart';

enum HealthVoicePanel { history, log, sos, contacts, contactEditor, dial }

typedef HealthVoiceRequest = ({
  HealthVoicePanel panel,
  String? family,
  String? owner,
  VitalType? vital,
  String? contactId,
});

extension HealthVoiceActions on AgentTools {
  bool isHealthAction(String name) => const {
    'health_vitals',
    'emergency_contacts',
    'open_sos',
    'get_vitals',
  }.contains(name);

  ({String name, Map<String, dynamic> arguments})? localHealthAction(
    String question,
  ) {
    if (RegExp(
      r'^(?:please )?(?:open|show) (?:the )?(?:sos|emergency help)(?: screen)?[.!?]?$',
      caseSensitive: false,
    ).hasMatch(question.trim())) {
      return (name: 'open_sos', arguments: const {});
    }
    return null;
  }

  Future<Map<String, Object?>> runHealthAction(
    String tool,
    Map<String, dynamic> arguments, {
    required String question,
    required Future<bool> Function(String) confirm,
    required bool Function() isCurrent,
  }) async {
    final family = store.sync.familyCode;
    final owner = store.thisPhoneProfile?.id;
    bool inScope() =>
        isCurrent() &&
        store.sync.familyCode == family &&
        store.thisPhoneProfile?.id == owner;
    if (!inScope() || negatesVoiceAction(question)) {
      return {'status': 'cancelled'};
    }

    Map<String, Object?> present(
      HealthVoicePanel panel, {
      VitalType? vital,
      String? id,
    }) {
      healthRequest = (
        panel: panel,
        family: family,
        owner: owner,
        vital: vital,
        contactId: id,
      );
      openSheet = 'health_action';
      return {
        'status': panel == HealthVoicePanel.dial
            ? 'opening the saved contact dialer confirmation'
            : 'opening the requested screen',
      };
    }

    if (tool == 'open_sos') return present(HealthVoicePanel.sos);
    final operation = AgentTools._text(arguments['operation']);
    if (tool == 'emergency_contacts') {
      return _runEmergencyContact(
        operation,
        arguments,
        question,
        confirm,
        inScope,
        (panel, id) => present(panel, id: id),
      );
    }

    final patient = await _vaultPatient(
      arguments,
      question,
      (_) async => false,
      inScope,
      verifyLocalizedProfile: true,
    );
    if (!inScope()) return {'status': 'cancelled'};
    if (patient == null || patient.$1 != (store.personalVaultPatientId ?? '')) {
      return {
        'error': 'Vitals on this phone belong to its own health profile.',
      };
    }
    if (tool == 'get_vitals') {
      return {'readings': run('get_vitals', const {})};
    }
    final requestedType = AgentTools._text(arguments['type']);
    final type = VitalType.values
        .where((type) => type.name == requestedType)
        .firstOrNull;
    if (requestedType.isNotEmpty &&
        (type == null ||
            !mentionsLocalizedLabel(
              question,
              type.value,
              _vitalAliases[type] ?? const [],
            ))) {
      return {'error': 'Choose the vital you want to use.'};
    }
    if (operation == 'history') {
      return present(HealthVoicePanel.history, vital: type);
    }
    if (operation != 'log') return {'error': 'Unknown vitals action.'};
    if (arguments['value'] == null && arguments['secondary'] == null) {
      return present(HealthVoicePanel.log, vital: type);
    }

    final value = parseVitalNumber('${arguments['value'] ?? ''}');
    final secondary = parseVitalNumber('${arguments['secondary'] ?? ''}');
    final notes = AgentTools._text(arguments['notes']);
    final reading = spokenVitalValues(question);
    if (type == null ||
        value == null ||
        (type == VitalType.bloodPressure
            ? secondary == null
            : arguments['secondary'] != null) ||
        reading.length != (secondary == null ? 1 : 2) ||
        reading.first != value ||
        (secondary != null && reading.last != secondary) ||
        _unsupportedVitalUnit.hasMatch(question) ||
        (notes.isNotEmpty && !mentionsProfile(question, notes))) {
      return {
        'error': 'Say the exact reading and use the units shown in Log Vital.',
      };
    }
    final key = (type, value, secondary);
    if (_loggedVitals.contains(key)) return {'status': 'done'};
    final label = LanguageManager.translate(type.value, store.currentLanguage);
    final display = secondary == null ? '$value' : '$value/$secondary';
    if (!await confirm('Log reading $label $display ${type.unit}?') ||
        !inScope()) {
      return {'status': 'cancelled'};
    }
    _loggedVitals.add(key);
    store.addVital(
      type: type,
      value: value,
      secondary: secondary,
      notes: notes,
    );
    return {'status': 'done'};
  }

  Future<Map<String, Object?>> _runEmergencyContact(
    String operation,
    Map<String, dynamic> arguments,
    String question,
    Future<bool> Function(String) confirm,
    bool Function() inScope,
    Map<String, Object?> Function(HealthVoicePanel, String?) present,
  ) async {
    if (operation == 'view') return present(HealthVoicePanel.contacts, null);
    final oldName = AgentTools._text(arguments['name']);
    final oldPhone = AgentTools._text(arguments['phone']);
    final name = AgentTools._text(arguments['new_name']);
    final phone = AgentTools._text(arguments['new_phone']);
    final relation = AgentTools._text(arguments['relationship']);
    final add = operation == 'add';
    final edit = operation == 'edit';
    if (add && name.isEmpty && phone.isEmpty) {
      return present(HealthVoicePanel.contactEditor, null);
    }
    await loadMedicineEvidence(question);
    if (!inScope()) return {'status': 'cancelled'};
    bool named(String name) =>
        mentionsProfile(question, name) ||
        mentionsLocalizedVaultName(question, name);
    final matches = store.emergencyContacts
        .where(
          (contact) =>
              mentionsPhoneNumber(question, contact.phone) ||
              named(contact.name),
        )
        .toList();
    // A model-selected spelling cannot resolve two contacts with the same name.
    final numberMatches = matches
        .where((c) => mentionsPhoneNumber(question, c.phone))
        .toList();
    final contact =
        (numberMatches.isEmpty ? matches : numberMatches).singleOrNull;
    if (!add &&
        (contact == null ||
            (oldName.isNotEmpty &&
                oldName.toLowerCase() != contact.name.toLowerCase()) ||
            (oldPhone.isNotEmpty &&
                _contactDigits(oldPhone) != _contactDigits(contact.phone)))) {
      return {'error': 'Choose the exact emergency contact.'};
    }
    final label = contact == null ? '' : '${contact.name} (${contact.phone})';
    if (operation == 'dial') {
      if (!_validEmergencyNumber(contact!.phone)) {
        return {'error': 'The saved emergency contact has no valid number.'};
      }
      return present(HealthVoicePanel.dial, contact.id);
    }
    if (edit && name.isEmpty && phone.isEmpty && relation.isEmpty) {
      return present(HealthVoicePanel.contactEditor, contact!.id);
    }
    if ((add && (name.isEmpty || phone.isEmpty)) ||
        (name.isNotEmpty && !named(name)) ||
        (phone.isNotEmpty &&
            (!_validEmergencyNumber(phone) ||
                !mentionsPhoneNumber(question, phone))) ||
        (relation.isNotEmpty && !named(relation))) {
      return {
        'error': 'Say the exact name and number for the emergency contact.',
      };
    }
    final prompt = switch (operation) {
      'add' => 'Add $name ($phone) as an emergency contact?',
      'edit' =>
        'Update emergency contact $label → ${name.isEmpty ? contact!.name : name} '
            '(${phone.isEmpty ? contact!.phone : phone})${relation.isEmpty ? '' : ' • $relation'}?',
      'remove' => 'Remove emergency contact $label?',
      _ => null,
    };
    if (prompt == null) return {'error': 'Unknown emergency contact action.'};
    final original = contact?.toJson();
    if (!await confirm(prompt) ||
        !inScope() ||
        (contact != null &&
            !store.emergencyContacts.any(
              (c) =>
                  c.id == contact.id &&
                  c.name == original!['name'] &&
                  c.phone == original['phone'] &&
                  c.relationship == original['relationship'],
            ))) {
      return {'status': 'cancelled'};
    }
    if (add) {
      if (!store.emergencyContacts.any(
        (c) =>
            c.name.toLowerCase() == name.toLowerCase() &&
            _contactDigits(c.phone) == _contactDigits(phone),
      )) {
        store.addEmergencyContact(
          name: name,
          relationship: relation,
          phone: phone,
        );
      }
    } else if (edit) {
      store.updateEmergencyContact(
        contact!.id,
        name: name.isEmpty ? contact.name : name,
        relationship: relation.isEmpty ? contact.relationship : relation,
        phone: phone.isEmpty ? contact.phone : phone,
      );
    } else {
      store.deleteEmergencyContact(contact!.id);
    }
    return {'status': 'done'};
  }
}

const _vitalAliases = {
  VitalType.heartRate: ['pulse', 'bpm'],
  VitalType.bloodPressure: ['bp'],
  VitalType.bloodSugar: ['glucose', 'blood glucose'],
};

final _unsupportedVitalUnit = RegExp(
  r'\b(?:fahrenheit|mmol|pounds?|lbs?|minutes?|stone)\b|(?<=\d)\s*°?\s*f\b',
  caseSensitive: false,
);

String _contactDigits(String phone) => phone.replaceAll(RegExp(r'\D'), '');

bool _validEmergencyNumber(String phone) =>
    RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(phone) &&
    _contactDigits(phone).length >= 7;
