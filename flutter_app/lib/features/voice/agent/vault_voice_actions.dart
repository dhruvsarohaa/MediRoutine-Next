part of 'agent_tools.dart';

List<Map<String, String>> _vaultDocumentRows(
  Iterable<MedicalDocument> documents,
) {
  final rows = <Map<String, String>>[];
  // Leave space inside the agent's 12,000-character tool-message limit for metadata and JSON escaping.
  var remaining = 10000;
  for (final doc in documents.take(20)) {
    final row = {
      'title': _clipVaultText(doc.title, 160),
      'category': doc.category.value,
      'date': DateFormat('yyyy-MM-dd').format(doc.date),
      'by': _clipVaultText(doc.doctorOrLabName, 100),
      'summary': _clipVaultText(doc.summary, 200),
    };
    remaining -= jsonEncode(row).length + 1;
    if (remaining < 0) break;
    rows.add(row);
  }
  return rows;
}

String _clipVaultText(String text, int limit) => text.length <= limit
    ? text
    : '${String.fromCharCodes(text.runes.take(limit))}...';

typedef VaultVoiceRequest = ({
  String patient,
  String? family,
  DocumentCategory? category,
  String query,
  bool openMatch,
  bool importing,
});

typedef ScannerVoiceRequest = ({
  String patient,
  String? family,
  bool medicineBox,
  bool? camera,
});

extension VaultVoiceActions on AgentTools {
  static const _profileError = {'error': 'Choose the exact patient profile.'};
  static final _negative = RegExp(
    r"\b(?:do not|don.t|never)\b|मत करो|मत बनाओ|नहीं बनाओ",
    caseSensitive: false,
  );
  static final _vaultNouns = RegExp(
    r'\b(?:vault|medical history|medical records?|records?|prescriptions?|reports?|vaccines?|imaging|discharge summaries)\b',
    caseSensitive: false,
  );
  static final _qr = RegExp(
    r'\bqr(?: code| share| link)?\b',
    caseSensitive: false,
  );
  static final _all = RegExp(
    r'\b(?:all|every)\b|सभी|सब|সব|બધા|ਸਾਰੇ|அனைத்து|అన్ని|ಎಲ್ಲಾ|എല്ലാ',
    caseSensitive: false,
  );

  bool isVaultAction(String name) => const {
    'get_documents',
    'vault_records',
    'start_scan',
    'create_vault_qr',
    'revoke_vault_qr',
  }.contains(name);

  /// Commands that the phone can execute even against the previous server catalog.
  ({String name, Map<String, dynamic> arguments})? localVaultAction(
    String question,
  ) {
    if (_negative.hasMatch(question)) return null;
    final start = RegExp(
      r'^(?:(?:please|can you|could you|would you)\s+)*(\w+)\b',
      caseSensitive: false,
    ).firstMatch(question.trim())?[1]?.toLowerCase();
    final lower = question.toLowerCase();
    final qr = _qr.hasMatch(question);
    if (qr && const {'revoke', 'disable', 'remove'}.contains(start)) {
      return (
        name: 'revoke_vault_qr',
        arguments: {'all': _all.hasMatch(question)},
      );
    }
    if (qr &&
        const {'make', 'create', 'generate', 'prepare'}.contains(start) &&
        _vaultNouns.hasMatch(question)) {
      return (name: 'create_vault_qr', arguments: const {});
    }
    final box = RegExp(
      r'\b(?:medicine (?:box|strip|package|pack)|pill bottle)\b',
    ).hasMatch(lower);
    final scanner = RegExp(r'\b(?:prescription|scanner)\b').hasMatch(lower);
    if ((box || scanner) &&
        (start == 'scan' ||
            (start == 'start' && lower.contains('scan')) ||
            (start == 'open' && lower.contains('scanner')))) {
      return (
        name: 'start_scan',
        arguments: {'mode': box ? 'medicine_box' : 'prescription'},
      );
    }
    if ((start == 'import' || (start == 'start' && lower.contains('import'))) &&
        RegExp(r'\b(?:file|pdf|document|report|record|prescription)\b')
            .hasMatch(lower)) {
      return (name: 'vault_records', arguments: {'operation': 'import'});
    }
    if (!const {'open', 'show', 'find', 'view'}.contains(start) || qr) {
      return null;
    }
    final titles = {
      for (final doc in store.medicalDocuments)
        if (mentionsProfile(question, doc.title)) doc.title,
    };
    if (titles.isEmpty && !_vaultNouns.hasMatch(question)) return null;
    final named = RegExp(
      r'\b(?:named|called|titled) (.+?)(?:\s+for\s+|[.!?]*$)',
      caseSensitive: false,
    ).firstMatch(question)?[1]?.trim();
    final namedReport = RegExp(
      r'^(?:(?:please|can you|could you|would you)\s+)*(?:open|show|find|view)\s+(?:the\s+)?(.+?)\s+report\s+for\b',
      caseSensitive: false,
    ).firstMatch(question.trim())?[1]?.trim();
    final title = titles.length == 1 ? titles.single : named ?? namedReport;
    final category = switch (lower) {
      _ when lower.contains('lab report') => DocumentCategory.labReport,
      _ when lower.contains('prescription') => DocumentCategory.prescription,
      _ when lower.contains('imaging') => DocumentCategory.diagnosticScan,
      _ when lower.contains('discharge summar') =>
        DocumentCategory.dischargeSummary,
      _ when lower.contains('vaccine') => DocumentCategory.vaccineCertificate,
      _ => null,
    };
    // Natural titles that are not local yet go to the model, which can supply a
    // search phrase for family records. Clear list requests use the local filter.
    if (title == null &&
        !RegExp(
          r'\b(?:medical history|vault|records|reports|prescriptions|vaccines|imaging|summaries)\b',
        ).hasMatch(lower)) {
      return null;
    }
    return (
      name: 'vault_records',
      arguments: {
        'operation': 'open',
        if (category != null && title == null) 'category': category.name,
        'query': ?title,
      },
    );
  }

  Future<Map<String, Object?>> runVaultAction(
    String name,
    Map<String, dynamic> arguments, {
    required String question,
    required Future<bool> Function(String) confirm,
    required bool Function() isCurrent,
  }) async {
    if (_negative.hasMatch(question) || !isCurrent()) {
      return {'status': 'cancelled'};
    }
    final profile = await _vaultPatient(
      arguments,
      question,
      confirm,
      isCurrent,
      verifyLocalizedProfile: const {
        'vault_records',
        'start_scan',
        'get_documents',
      }.contains(name),
    );
    if (!isCurrent()) return {'status': 'cancelled'};
    if (profile == null) return _profileError;
    final (patient, profileSpecified) = profile;
    final family = store.sync.familyCode;
    switch (name) {
      case 'vault_records' || 'get_documents':
        final lookup = name == 'get_documents';
        final operation = AgentTools._text(arguments['operation']);
        final categoryName = AgentTools._text(arguments['category']);
        final category = DocumentCategory.values
            .where((item) => item.name == categoryName)
            .firstOrNull;
        final query = AgentTools._text(arguments['query']);
        if ((!lookup && !const {'open', 'import'}.contains(operation)) ||
            query.length > 120 ||
            (categoryName.isNotEmpty && category == null)) {
          return {'error': 'Choose a valid Vault action and filter.'};
        }
        if (lookup) {
          return _lookupVaultDocuments(
            patient: patient,
            family: family,
            query: query,
            category: category,
            isCurrent: isCurrent,
          );
        }
        final importing = operation == 'import';
        vaultRequest = (
          patient: patient,
          family: family,
          category: importing ? null : category,
          query: importing ? '' : query,
          openMatch: !importing && query.isNotEmpty,
          importing: importing,
        );
        openSheet = 'vault_records';
        return {
          'status': importing
              ? 'opening the file picker'
              : 'opening saved records',
          'profile': _vaultProfileLabel(patient),
        };
      case 'start_scan':
        final mode = AgentTools._text(arguments['mode']);
        final source = AgentTools._text(arguments['source']);
        if (!const {'prescription', 'medicine_box'}.contains(mode) ||
            !const {'', 'choose', 'camera', 'photos'}.contains(source)) {
          return {'error': 'Choose a scanner mode and image source.'};
        }
        final camera = requestedScannerCamera(question);
        scannerRequest = (
          patient: patient,
          family: family,
          medicineBox: mode == 'medicine_box',
          camera: camera,
        );
        openSheet = 'prescription_scan';
        return {
          'status': switch (camera) {
            true => 'opening the camera',
            false => 'opening the photo picker',
            null => 'opening the scanner source choices',
          },
          'profile': _vaultProfileLabel(patient),
        };
      case 'create_vault_qr':
        final history = RegExp(
          r'\b(?:medical history|health history|medical records?)\b',
          caseSensitive: false,
        );
        final subset = RegExp(
          r'\b(?:only|just|prescriptions?|(?:lab )?reports?|scans?|vaccines?|discharge summaries)\b',
          caseSensitive: false,
        );
        if ((subset.hasMatch(question) && !history.hasMatch(question)) ||
            RegExp(
              r'\b(?:latest|newest|specific|only)\b',
              caseSensitive: false,
            ).hasMatch(question)) {
          return {
            'error': 'A medical history QR includes all saved records for that patient.',
          };
        }
        final scope = {'member_id': patient};
        if (!authorizesMedicalHistoryQr(question)) {
          final prompt = confirmation(name, scope);
          if (prompt != null && !await confirm(prompt)) {
            return {'status': 'cancelled'};
          }
        }
        if (!isCurrent() ||
            store.sync.familyCode != family ||
            !store.isVaultPatientAvailable(patient)) {
          return {'status': 'cancelled'};
        }
        return (run(name, scope) as Map).cast<String, Object?>();
      case 'revoke_vault_qr':
        return _revokeVaultShares(
          patient: profileSpecified ? patient : null,
          family: family,
          all: arguments['all'] == true && _all.hasMatch(question),
          confirm: confirm,
          isCurrent: isCurrent,
        );
    }
    return {'error': 'Unknown Vault action.'};
  }

  Future<(String, bool)?> _vaultPatient(
    Map<String, dynamic> arguments,
    String question,
    Future<bool> Function(String) confirm,
    bool Function() isCurrent, {
    required bool verifyLocalizedProfile,
  }) async {
    final family = store.sync.familyCode;
    final supplied =
        AgentTools._text(arguments['member_id']).isNotEmpty ||
        AgentTools._text(arguments['member_name']).isNotEmpty;
    final chosen = supplied ? _patient(arguments) : null;
    if (supplied && chosen == null) return null;
    var requested = _requestedProfileId(question);
    if (verifyLocalizedProfile) {
      try {
        await loadMedicineEvidence(question);
      } on Object {
        // Missing translations leave the regular name check and confirmation in place.
      }
      if (!isCurrent() || store.sync.familyCode != family) return null;
      final named = store.familyMembers
          .where(
            (member) =>
                mentionsProfile(question, member.name) ||
                mentionsLocalizedVaultName(question, member.name),
          )
          .toList();
      final related = store.familyMembers
          .where(
            (member) =>
                !store.isThisPhone(member) &&
                mentionsLocalizedVaultRelation(question, member.relation),
          )
          .toList();
      if (named.isEmpty &&
          related.isNotEmpty &&
          !related.any((member) => member.id == chosen?.id)) {
        return null;
      }
      if (named.isNotEmpty &&
          (related.isNotEmpty ||
              (requested == null &&
                  named.any(
                    (member) => !mentionsProfile(question, member.name),
                  )))) {
        final candidates = named
            .where(
              (member) =>
                  related.isEmpty ||
                  related.any((relative) => relative.id == member.id),
            )
            .toList();
        if (candidates.length != 1 ||
            (requested != null && candidates.single.id != requested)) {
          return null;
        }
        requested = candidates.single.id;
        if (mentionsLocalizedOwnRecords(question) &&
            requested != store.personalVaultPatientId) {
          return null;
        }
      }
    }
    final named = store.familyMembers
        .where((member) => mentionsProfile(question, member.name))
        .toList();
    if (requested == null && named.isEmpty) {
      final aliases = store.familyMembers.where((member) {
        final names = switch (member.relation.toLowerCase()) {
          'mother' => const ['mom', 'mum'],
          'father' => const ['dad'],
          _ => const <String>[],
        };
        return names.any((alias) => mentionsRelationship(question, alias));
      }).toList();
      if (aliases.length == 1) requested = aliases.single.id;
      if (aliases.length > 1) return null;
    }
    if (requested == null &&
        (named.isNotEmpty ||
            refersToAnotherPerson(question) ||
            store.familyMembers.any(
              (member) => mentionsRelationship(question, member.relation),
            ))) {
      return null;
    }
    if (requested != null && supplied && requested != chosen?.id) return null;
    final own = RegExp(
      r'\b(?:for me|for myself|my own|my (?:records?|medical (?:records?|history)))\b',
      caseSensitive: false,
    ).hasMatch(question);
    if (own && requested != null && requested != store.personalVaultPatientId) {
      return null;
    }
    if (requested == null &&
        !supplied &&
        !own &&
        RegExp(
          r'\bfor (?!my doctor\b|the doctor\b|a doctor\b|sharing\b|\d+\b)\S',
          caseSensitive: false,
        ).hasMatch(question)) {
      return null;
    }
    final patient =
        requested ?? chosen?.id ?? store.personalVaultPatientId ?? '';
    if (requested == null && chosen?.own == false) {
      if (own ||
          !await confirm(
            'Use ${_vaultProfileLabel(patient)} for this Vault action?',
          )) {
        return null;
      }
    }
    if (!isCurrent() ||
        store.sync.familyCode != family ||
        !store.isVaultPatientAvailable(patient)) {
      return null;
    }
    return (patient, requested != null || supplied || own);
  }

  String _vaultProfileLabel(String patient) {
    final person = store.familyMembers
        .where((member) => member.id == patient)
        .firstOrNull;
    if (person != null) return store.memberPickerLabel(person);
    return patient.isEmpty ? store.userName : 'the previous patient profile';
  }

  Future<Map<String, Object?>> _lookupVaultDocuments({
    required String patient,
    required String? family,
    required String query,
    required DocumentCategory? category,
    required bool Function() isCurrent,
  }) async {
    final api = vault;
    final includesFamily = family != null && patient.isNotEmpty;
    List<FamilyVaultRecord>? shared;
    if (includesFamily && api != null) {
      try {
        shared = await api.listFamily(family);
      } on Object {
        // Keep local results usable and tell the caller the family lookup failed.
      }
    }
    if (!isCurrent() ||
        store.sync.familyCode != family ||
        !store.isVaultPatientAvailable(patient)) {
      return {'status': 'cancelled'};
    }
    final records =
        {
              for (final item in shared ?? const <FamilyVaultRecord>[])
                if (item.document.patientId == patient)
                  item.document.id: item.document,
              for (final doc in store.medicalDocuments)
                if (store.vaultRecordBelongsTo(doc, patient)) doc.id: doc,
            }.values
            .where(
              (doc) =>
                  (category == null || doc.category == category) &&
                  doc.matchesVaultQuery(query),
            )
            .toList()
          ..sort((first, second) => second.date.compareTo(first.date));
    return {
      'profile': _clipVaultText(_vaultProfileLabel(patient), 140),
      'documents': _vaultDocumentRows(records),
      'matched_count': records.length,
      if (includesFamily) 'family_records_available': shared != null,
    };
  }

  Future<Map<String, Object?>> _revokeVaultShares({
    required String? patient,
    required String? family,
    required bool all,
    required Future<bool> Function(String) confirm,
    required bool Function() isCurrent,
  }) async {
    final api = vault;
    if (api == null) return {'error': 'Vault sharing is unavailable.'};
    var revoked = 0;
    try {
      final owner = api.owner;
      final history = await store.vaultShares.forAccount(
        origin: api.origin,
        owner: owner,
        now: store.now,
      );
      final matches = history
          .where(
            (share) =>
                share.family == family &&
                (patient == null || share.patient == patient),
          )
          .toList();
      if (matches.isEmpty) {
        return {
          'error': 'No active QR links created on this phone for that profile.',
        };
      }
      final selected = all ? matches : [matches.first];
      final first = selected.first;
      final prompt = selected.length == 1
          ? 'Revoke the QR for ${_vaultProfileLabel(first.patient)} that expires at ${DateFormat.jm().format(first.expires)}?'
          : patient == null
          ? 'Revoke ${selected.length} QR links?'
          : 'Revoke ${selected.length} QR links for ${_vaultProfileLabel(patient)}?';
      if (!isCurrent() || !await confirm(prompt)) {
        return {'status': 'cancelled'};
      }
      for (final share in selected) {
        if (!isCurrent() ||
            family != store.sync.familyCode ||
            owner != api.owner) {
          break;
        }
        await api.revokeBeam(share.code);
        revoked++;
        await store.vaultShares.forget(share, store.now);
      }
      return {
        'status': revoked == selected.length ? 'revoked' : 'cancelled',
        'revoked': revoked,
      };
    } on Object {
      return {
        'error': 'Could not finish revoking the QR links. Try again.',
        'revoked': revoked,
      };
    }
  }
}
