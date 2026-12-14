import 'dart:convert';

import 'package:intl/intl.dart';

import '../../../core/api/api_client.dart';
import '../../../core/i18n/language_manager.dart';
import '../../../core/platform/emergency_location.dart';
import '../../../core/sync/sync_service.dart';
import '../../../core/util/dates.dart';
import '../../../models/diet_plan.dart';
import '../../../models/dose_recurrence.dart';
import '../../../models/family_member.dart';
import '../../../models/insurance_policy.dart';
import '../../../models/medical_document.dart';
import '../../../models/medicine.dart';
import '../../../models/scheduled_dose.dart';
import '../../../models/vital.dart';
import '../../../store/app_store.dart';
import '../../doctors/doctor_directory_api.dart';
import '../../insurance/insurance_plan_catalog.dart';
import '../../profile/add_vital_sheet.dart' show parseVitalNumber;
import '../../vault/vault_api.dart';
import 'direct_voice_request.dart';

part 'doctor_voice_actions.dart';
part 'family_voice_actions.dart';
part 'health_voice_actions.dart';
part 'benefit_voice_actions.dart';
part 'vault_voice_actions.dart';

/// The on-device counterpart to the action catalog in BackendNext/voice_policy.py.
class AgentTools {
  AgentTools(this.store, {this.directory, this.locate, this.vault});

  final AppStore store;
  final DoctorDirectoryApi? directory;
  final VaultApi? vault;
  final Future<EmergencyLocation> Function()? locate;

  /// Set by `open_screen`; the voice sheet closes after the answer so the screen is visible.
  bool openedScreen = false;

  /// Set by `open_diet_plan`: the voice sheet closes and the Diet Plan sheet opens.
  String? openSheet;
  DoctorSearchRequest? doctorSearch;
  DoctorProfile? doctorProfile;
  RegistryMatch? registration;
  ClinicAppointmentContact? clinicDial;
  String? bookingPatientFilter;
  ({String patient, String? family})? vaultQr;
  VaultVoiceRequest? vaultRequest;
  ScannerVoiceRequest? scannerRequest;
  FamilyVoiceRequest? familyRequest;
  HealthVoiceRequest? healthRequest;
  BenefitVoiceRequest? benefitRequest;
  final _refilledStock = <String>{};
  final _loggedVitals = <(VitalType, double, double?)>{};

  void beginTurn() {
    clearPresentation();
    _refilledStock.clear();
    _loggedVitals.clear();
  }

  void clearPresentation() {
    openedScreen = false;
    openSheet = null;
    doctorSearch = null;
    doctorProfile = null;
    registration = null;
    clinicDial = null;
    bookingPatientFilter = null;
    vaultQr = null;
    vaultRequest = null;
    scannerRequest = null;
    familyRequest = null;
    healthRequest = null;
    benefitRequest = null;
  }

  static const changing = {
    'mark_dose',
    'set_doses_taken',
    'add_medicine',
    'create_vault_qr',
    'refill_medicine',
    'remove_medicine',
    'add_family_member',
    'save_diet_plan',
    'update_diet_meal',
  };

  static const _tabs = {
    'home': 0,
    'schedule': 1,
    'doctors': 2,
    'vault': 3,
    'profile': 4,
    'family': 5,
  };

  static const _sheets = {
    'bookings',
    'diet',
    'govt_schemes',
    'insurance',
    'insurance_comparison',
    'medicine_savings',
    'notifications',
    'reminder_settings',
    'medicine_stock',
    'prescription_scan',
    'language',
  };

  bool needsConfirmation(String name) => changing.contains(name);

  Map<String, Object?>? profileMismatch(
    String tool,
    Map<String, dynamic> arguments,
    String question,
  ) {
    if (!const {
      'set_doses_taken',
      'remove_medicine',
      'refill_medicine',
      'open_medicine_schedule',
    }.contains(tool)) {
      return null;
    }
    final requested = _requestedProfileId(question);
    if (requested == null) return null;
    final selected = switch (tool) {
      'set_doses_taken' when arguments['scope'] == 'family' => null,
      'open_medicine_schedule' when arguments['all_family'] == true => null,
      'refill_medicine' when !arguments.containsKey('stock_before') =>
        store.medicineById(_text(arguments['medicine_id']))?.assignedMemberId,
      _ => _patient(arguments)?.id,
    };
    if (selected == requested) return null;
    return {
      'error': 'The request refers to a different profile. Look up the dose or medicine for this member ID.',
      'member_id': requested,
    };
  }

  bool directlyAuthorized(
    String tool,
    Map<String, dynamic> a,
    String question,
  ) {
    if (tool == 'set_doses_taken') {
      final target = _doseTarget(a);
      if (target == null || target.doses.isEmpty) return false;
      final scope = a['scope'];
      if (scope == 'family' &&
          store.familyMembers.any(
            (member) => mentionsProfile(question, member.name),
          )) {
        return false;
      }
      if (scope != 'family' &&
          !_profileWasRequested(target.memberId!, question)) {
        return false;
      }
      final medicine = target.medicine;
      if (medicine != null &&
          !_medicineWasRequested(medicine, target.memberId!, question)) {
        return false;
      }
      // A medicine name in a profile-wide request may limit what the user
      // wants to mark, even if Gemini dropped that restriction.
      if (medicine == null &&
          store.medicines.any(
            (medicine) => mentionsMedicine(question, medicine),
          )) {
        return false;
      }
      final single = scope == 'dose' ? target.doses.single : null;
      return authorizesDoseUpdate(
        question,
        taken: a['taken'] as bool,
        multiple: single == null,
        wholeFamily: scope == 'family',
        count: target.doses.length,
        doseTime: single == null
            ? null
            : (single.scheduledTime.hour, single.scheduledTime.minute),
        timeRequired:
            single != null &&
            store.todaySchedule
                    .where(
                      (d) =>
                          d.medicineId == single.medicineId &&
                          store.doseBelongsTo(d, target.memberId!),
                    )
                    .length >
                1,
      );
    }
    if (tool == 'refill_medicine' &&
        a.containsKey('stock_before') &&
        _stockProblem(a) == null) {
      final medicine = _ownedMedicine(a)!;
      final memberId = _patient(a)!.id!;
      return _profileWasRequested(memberId, question) &&
          _medicineWasRequested(medicine, memberId, question) &&
          authorizesStockRefill(question, _int(a['amount'])!);
    }
    if (tool == 'add_medicine' && _addMedicineProblem(a) == null) {
      final patient = _patient(a)!;
      if (!_unambiguousProfile(patient.id, question)) return false;
      return authorizesMedicineSchedule(
        question,
        name: _text(a['name']),
        dosage: _text(a['dosage']),
        quantity: _int(a['quantity'])!,
        form: _text(a['form']),
        mealTiming: _text(a['timing']),
        times: _times(a)!,
        otherPatient: patient.own ? null : patient.name,
      );
    }
    final patient = tool == 'create_vault_qr' ? _patient(a) : null;
    if (patient != null && _unambiguousProfile(patient.id, question)) {
      return authorizesMedicalHistoryQr(
        question,
        otherPatient: patient.own ? null : patient.name,
      );
    }
    return false;
  }

  bool _unambiguousProfile(String? id, String question) => !store.familyMembers
      .any((m) => m.id != id && mentionsProfile(question, m.name));

  String? _namedProfileId(String question) {
    final mentioned = store.familyMembers
        .where((member) => mentionsProfile(question, member.name))
        .toList();
    if (mentioned.length <= 1) return mentioned.firstOrNull?.id;
    final name = mentioned.first.name.toLowerCase();
    if (!mentioned.every((member) => member.name.toLowerCase() == name)) {
      return null;
    }
    final relationships = mentioned
        .where((member) => mentionsProfile(question, member.relation))
        .toList();
    return relationships.length == 1 ? relationships.single.id : null;
  }

  String? _requestedProfileId(String question) {
    final named = _namedProfileId(question);
    if (named != null) return named;
    if (store.familyMembers.any(
      (member) => mentionsProfile(question, member.name),
    )) {
      return null;
    }
    final relatives = store.familyMembers
        .where(
          (member) =>
              !store.isThisPhone(member) &&
              mentionsRelationship(question, member.relation),
        )
        .toList();
    if (relatives.isNotEmpty) {
      return relatives.length == 1 ? relatives.single.id : null;
    }
    return explicitlyRequestsOwnMedicines(question, store.medicines)
        ? store.thisPhoneProfile?.id
        : null;
  }

  bool _profileWasRequested(String id, String question) {
    final requested = _requestedProfileId(question);
    if (requested != null) return requested == id;
    return id == store.thisPhoneProfile?.id &&
        !refersToAnotherPerson(question) &&
        !store.familyMembers.any(
          (member) =>
              mentionsProfile(question, member.name) ||
              mentionsRelationship(question, member.relation),
        );
  }

  bool _medicineWasRequested(
    Medicine medicine,
    String memberId,
    String question,
  ) =>
      mentionsMedicine(question, medicine) &&
      !store.medicines.any(
        (other) =>
            other.id != medicine.id &&
            store.medicineBelongsTo(other, memberId) &&
            mentionsMedicine(question, other),
      );

  String _profileLabel(String memberId) => store.memberPickerLabel(
    store.familyMembers.firstWhere((member) => member.id == memberId),
  );

  Medicine? _ownedMedicine(Map<String, dynamic> a) {
    final id = _patient(a)?.id;
    final medicine = store.medicineById(_text(a['medicine_id']));
    if (id == null || medicine == null) return null;
    return store.medicineBelongsTo(medicine, id) ? medicine : null;
  }

  ({List<ScheduledDose> doses, String? memberId, Medicine? medicine})?
  _doseTarget(Map<String, dynamic> a) {
    if (a['taken'] is! bool) return null;
    final scope = a['scope'];
    if (scope == 'family') {
      if (const [
        'member_id',
        'member_name',
        'medicine_id',
        'dose_id',
      ].any(a.containsKey)) {
        return null;
      }
      return (doses: store.todaySchedule, memberId: null, medicine: null);
    }
    final id = _patient(a)?.id;
    if (id == null) return null;
    switch (scope) {
      case 'dose':
        if (a.containsKey('medicine_id')) return null;
        final dose = _dose(a['dose_id']);
        if (dose == null || !store.doseBelongsTo(dose, id)) return null;
        final med = store.medicineById(dose.medicineId);
        if (med == null || !store.medicineBelongsTo(med, id)) return null;
        return (doses: [dose], memberId: id, medicine: med);
      case 'medicine':
        if (a.containsKey('dose_id')) return null;
        final med = _ownedMedicine(a);
        if (med == null) return null;
        return (
          doses: store.todaySchedule
              .where(
                (d) => d.medicineId == med.id && store.doseBelongsTo(d, id),
              )
              .toList(),
          memberId: id,
          medicine: med,
        );
      case 'profile':
        if (a.containsKey('medicine_id') || a.containsKey('dose_id')) {
          return null;
        }
        return (
          doses: store.todaySchedule
              .where((d) => store.doseBelongsTo(d, id))
              .toList(),
          memberId: id,
          medicine: null,
        );
    }
    return null;
  }

  String? _stockProblem(Map<String, dynamic> a) {
    final amount = _int(a['amount']);
    if (amount == null || amount <= 0) return 'amount must be positive';
    if (!a.containsKey('stock_before')) {
      return store.medicineById(_text(a['medicine_id'])) == null
          ? 'no medicine with that id'
          : null;
    }
    final med = _ownedMedicine(a);
    if (med == null) return 'choose the exact medicine and family profile';
    if (_refilledStock.contains(med.id)) {
      return 'stock was already refilled in this request';
    }
    if (_int(a['stock_before']) != med.stockCount) {
      return 'stock has changed; check it before trying the refill again';
    }
    return null;
  }

  /// The question shown before a change, e.g. "Mark Vitamin D3 1000 IU (12:30 PM) as taken?".
  /// Null when the request is not valid (unknown dose, missing values): the tool then reports the
  /// problem to the model instead of asking the user.
  String? confirmation(String name, Map<String, dynamic> a) {
    switch (name) {
      case 'mark_dose':
        final dose = _dose(a['dose_id']);
        if (dose == null) return null;
        final taken = a['taken'] != false;
        return taken
            ? 'Mark ${store.medicineLabel(dose.medicineName)} (${dose.timeString}) as taken?'
            : 'Mark ${store.medicineLabel(dose.medicineName)} (${dose.timeString}) as not taken?';
      case 'add_medicine':
        if (_addMedicineProblem(a) != null) return null;
        return 'Add ${store.medicineLabel("${a['name']}")} ${a['dosage']}: ${a['quantity']} ${a['form']}, '
            '${a['timing']}, every day at ${_timeLabels(_times(a)!).join(', ')}, for ${_patient(a)!.name}?';
      case 'set_doses_taken':
        final target = _doseTarget(a);
        if (target == null || target.doses.isEmpty) return null;
        final status = a['taken'] == true ? 'taken' : 'not taken';
        final who = target.memberId == null
            ? store.tr('Family')
            : _profileLabel(target.memberId!);
        final medicine = target.medicine;
        if (a['scope'] == 'dose') {
          final dose = target.doses.single;
          return 'Mark ${store.medicineLabel(dose.medicineName)} '
              '(${dose.timeString} • $who) as $status?';
        }
        final label = medicine == null
            ? store.tr("Today's Schedule")
            : store.medicineLabel(medicine.name);
        return 'Mark $label (${store.tr('All')} • $who) as $status?';
      case 'create_vault_qr':
        final patient = _patient(a);
        if (patient == null) return null;
        return 'Create a 15-minute QR for the saved medical records of ${patient.name}?';
      case 'refill_medicine':
        if (_stockProblem(a) != null) return null;
        final med = store.medicineById(_text(a['medicine_id']))!;
        final amount = _int(a['amount'])!;
        final id = a.containsKey('stock_before') ? _patient(a)?.id : null;
        final owner = id == null ? '' : ' (${_profileLabel(id)})';
        return 'Add $amount to ${store.medicineLabel(med.name)} ${med.dosage}$owner stock '
            '(now ${med.stockCount})?';
      case 'remove_medicine':
        final med = _ownedMedicine(a);
        if (med == null) return null;
        return 'Remove ${store.medicineLabel(med.name)} + ${store.tr('Reminders').toLowerCase()} '
            'from ${_profileLabel(_patient(a)!.id!)}?';
      case 'add_family_member':
        final name = '${a['name'] ?? ''}'.trim();
        if (name.isEmpty) return null;
        return 'Add $name (${a['relation'] ?? 'Family'}) to your family?';
      case 'save_diet_plan':
        final plan = _planFrom(a);
        if (plan == null) return null;
        final kcal = plan.totalKcal == null
            ? ''
            : ', about ${plan.totalKcal} kcal';
        return 'Save "${plan.title}" as ${plan.memberName}\'s diet plan '
            '(${plan.meals.length} meals$kcal, estimated)?';
      case 'update_diet_meal':
        final change = _mealChange(a);
        if (change == null) return null;
        final (plan, meal, remove) = change;
        final which = plan.isSample ? 'the sample plan' : '"${plan.title}"';
        return remove
            ? 'Remove ${meal.name} from $which?'
            : 'Change ${meal.name} in $which to: ${meal.items.join(', ')}?';
    }
    return null;
  }

  /// A plan from `save_diet_plan` arguments; null when there are no usable meals.
  PersonalDietPlan? _planFrom(Map<String, dynamic> a) {
    final meals = [
      for (final m in (a['meals'] as List?) ?? const [])
        if (m is Map) _meal(m.cast<String, dynamic>()),
    ].whereType<PlanMeal>().toList();
    if (meals.isEmpty) return null;
    final who = '${a['member_name'] ?? ''}'.trim();
    return PersonalDietPlan(
      title: '${a['title'] ?? ''}'.trim().isEmpty
          ? 'Diet plan'
          : '${a['title']}'.trim(),
      memberName: who.isEmpty ? store.userName : who,
      goal: '${a['goal'] ?? ''}'.trim(),
      dietType: '${a['diet_type'] ?? ''}'.trim(),
      cuisine: '${a['cuisine'] ?? ''}'.trim(),
      likes: _strings(a['likes']),
      dislikes: _strings(a['dislikes']),
      allergies: _strings(a['allergies']),
      notes: '${a['notes'] ?? ''}'.trim(),
      meals: meals,
    );
  }

  PlanMeal? _meal(Map<String, dynamic> m) {
    final items = _strings(m['items']);
    final name = '${m['name'] ?? ''}'.trim();
    if (items.isEmpty || name.isEmpty) return null;
    return PlanMeal(
      name: name,
      time: '${m['time'] ?? ''}'.trim(),
      items: items,
      kcal: _int(m['kcal']),
      proteinG: _int(m['protein_g']),
    );
  }

  /// The plan, the new meal, and whether it is removed, for `update_diet_meal`.
  (PersonalDietPlan, PlanMeal, bool)? _mealChange(Map<String, dynamic> a) {
    final id = '${a['plan_id'] ?? ''}';
    final plan = id == 'sample' || id == PersonalDietPlan.sampleId
        ? store.sampleDietPlan
        : store.dietPlanById(id);
    if (plan == null) return null;
    final name = '${a['meal_name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final old = plan.meals
        .where((m) => m.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (a['remove'] == true) {
      return old == null ? null : (plan, old, true);
    }
    final items = _strings(a['items']);
    if (items.isEmpty) return null;
    return (
      plan,
      PlanMeal(
        name: old?.name ?? name,
        time: '${a['time'] ?? old?.time ?? ''}'.trim(),
        items: items,
        kcal: _int(a['kcal']) ?? (a.containsKey('kcal') ? null : old?.kcal),
        proteinG:
            _int(a['protein_g']) ??
            (a.containsKey('protein_g') ? null : old?.proteinG),
      ),
      false,
    );
  }

  Map<String, dynamic> _planJson(PersonalDietPlan p) => {
    'id': p.isSample ? 'sample' : p.id,
    'title': p.title,
    'for': p.isSample ? 'sample (anyone)' : p.memberName,
    'goal': p.goal,
    'diet_type': p.dietType,
    'cuisine': p.cuisine,
    'likes': p.likes,
    'dislikes': p.dislikes,
    'allergies': p.allergies,
    'meals': [
      for (final m in p.meals)
        {
          'name': m.name,
          'time': m.time,
          'items': m.items,
          'kcal': m.kcal,
          'protein_g': m.proteinG,
        },
    ],
  };

  static List<String> _strings(Object? v) => [
    for (final s in (v is List ? v : const []))
      if ('$s'.trim().isNotEmpty) '$s'.trim(),
  ];

  /// Today's doses and the medicine list, sent with every question so the assistant can answer the
  /// most common questions without a tool round trip (`snapshot` in Backend/agent.py).
  Map<String, dynamic> snapshot() => {
    'today_schedule': run('get_today_schedule', const {}),
    'medicines': run('get_medicines', const {}),
    if (store.thisPhoneProfile case final profile?)
      'active_profile_id': profile.id,
    'family_profiles': [
      for (final member in store.familyMembers)
        {
          'id': member.id,
          'name': member.name,
          'relation': store.isThisPhone(member) ? 'You' : member.relation,
        },
    ],
  };

  /// Runs [name] and returns a JSON-able result for the model.
  Object? run(String name, Map<String, dynamic> a) {
    switch (name) {
      case 'get_today_schedule':
        return [
          for (final d in store.todaySchedule)
            {
              'id': d.id,
              'time': DateFormat('HH:mm').format(d.scheduledTime),
              'medicine': d.medicineName,
              'medicine_id': d.medicineId,
              if (d.assignedMemberId != null) 'member_id': d.assignedMemberId,
              'how': d.doseDescription,
              'for': d.assignedMemberName,
              'taken': d.isTaken,
              if (d.takenByName != null) 'taken_by': d.takenByName,
            },
        ];
      case 'get_medicines':
        return [
          for (final m in store.medicines)
            {
              'id': m.id,
              'name': m.name,
              'dosage': m.dosage,
              'form': m.form.value,
              'for': m.assignedMemberName,
              if (m.assignedMemberId != null) 'member_id': m.assignedMemberId,
              'pills_left': m.stockCount,
              'low_stock': m.isLowStock,
              'expiry': DateFormat('yyyy-MM-dd').format(m.expiryDate),
              'expiring_soon': m.isExpiringSoon(store.now),
            },
        ];
      case 'get_family_members':
        return [
          for (final m in store.familyMembers)
            {
              'id': m.id,
              'name': m.name,
              'relation': store.isThisPhone(m) ? 'You' : m.relation,
              if (m.age > 0) 'age': m.age,
              'condition': m.primaryCondition,
            },
        ];
      case 'get_vitals':
        return [
          for (final type in VitalType.values)
            if (store.loggedVitals(type).firstOrNull case final v?)
              {
                'type': type.value,
                'value': v.displayValue,
                'unit': type.unit,
                'status': v.status,
                'date': DateFormat('yyyy-MM-dd HH:mm').format(v.date),
              },
        ];
      case 'get_documents':
        return _vaultDocumentRows(
          store.medicalDocuments.where(store.isPersonalVaultRecord),
        );
      case 'get_doctor_summary':
        return {'summary': store.generateDoctorShiftSummary()};
      case 'open_screen':
        final target = _text(a['screen']);
        if (_sheets.contains(target)) {
          openSheet = target;
          return {'status': 'opening', 'screen': target};
        }
        final tab = _tabs[target];
        if (tab == null) return {'error': 'unknown screen'};
        store.selectedTab = tab;
        openedScreen = true;
        return {'status': 'opened', 'screen': a['screen']};
      case 'find_doctors':
        final requested = _text(a['specialty']).toLowerCase();
        final specialty = doctorSearchSpecialties.firstWhere(
          (item) => item.toLowerCase() == requested,
          orElse: () => '',
        );
        final area = _text(a['area']);
        final name = _text(a['name']);
        if (specialty.isEmpty || area.length > 120 || name.length > 120) {
          return {
            'error':
                'choose a supported specialty and a valid town or PIN code',
          };
        }
        doctorSearch = (specialty: specialty, area: area, name: name);
        openSheet = 'doctor_search';
        return {
          'status': 'search will start when the directory opens',
          'specialty': specialty,
        };
      case 'open_medicine_schedule':
        final patient = a['all_family'] == true ? null : _patient(a);
        if (a['all_family'] != true && patient?.id == null) {
          return {'error': 'choose the exact profile by id'};
        }
        final query = _text(a['query']);
        if (query.length > 120) return {'error': 'medicine search is too long'};
        store.openSchedule(memberId: patient?.id, query: query);
        openedScreen = true;
        return {'status': 'opened', 'profile': patient?.name ?? 'whole family'};
      case 'create_vault_qr':
        final patient = _patient(a);
        if (patient == null) {
          return {'error': 'choose a specific family profile by id'};
        }
        final family = store.sync.familyCode;
        final hasLocal = store.medicalDocuments.any(
          (doc) => patient.own
              ? store.isPersonalVaultRecord(doc)
              : store.vaultPatientId(doc) == patient.id,
        );
        if (!hasLocal && (family == null || patient.id == null)) {
          return {'error': 'no saved medical records for this profile'};
        }
        vaultQr = (patient: patient.id ?? '', family: family);
        openSheet = 'vault_qr';
        return {
          'status': 'preparing the QR in Medical Vault',
          'profile': patient.name,
        };
      case 'mark_dose':
        final dose = _dose(a['dose_id']);
        if (dose == null) return {'error': 'no dose with that id today'};
        final taken = a['taken'] != false;
        if (dose.isTaken != taken) store.toggleDoseTaken(dose.id);
        return {
          'status': 'done',
          'medicine': dose.medicineName,
          'taken': taken,
        };
      case 'set_doses_taken':
        final target = _doseTarget(a);
        if (target == null) {
          return {'error': 'choose the exact doses and profile'};
        }
        if (target.doses.isEmpty) return {'status': 'no matching doses today'};
        final taken = a['taken'] as bool;
        final changed = store.setDosesTaken({
          for (final d in target.doses) d.id,
        }, taken: taken);
        return {
          'status': changed == 0 ? 'already set' : 'done',
          'changed': changed,
          'matched': target.doses.length,
          'taken': taken,
        };
      case 'add_medicine':
        final problem = _addMedicineProblem(a);
        if (problem != null) return {'error': problem};
        final patient = _patient(a)!;
        final name = _text(a['name']);
        final dosage = _text(a['dosage']);
        final form = MedicineForm.values.firstWhere(
          (f) => f.value == a['form'],
        );
        final quantity = _int(a['quantity'])!;
        final timing = MealTiming.values.firstWhere(
          (t) => t.value == a['timing'],
        );
        final times = _times(a)!;
        final matching = store.medicines.where(
          (m) =>
              m.name.toLowerCase() == name.toLowerCase() &&
              m.dosage.toLowerCase() == dosage.toLowerCase() &&
              (patient.id != null
                  ? store.medicineBelongsTo(m, patient.id!)
                  : m.assignedMemberId == null &&
                        m.assignedMemberName == patient.name),
        );
        final existing = matching.map((m) => m.id).toSet();
        final collisions = store.scheduledDoseSlots.where(
          (d) =>
              existing.contains(d.medicineId) &&
              times.contains((d.scheduledTime.hour, d.scheduledTime.minute)),
        );
        if (collisions.isNotEmpty) {
          final identical = collisions.every((d) {
            final m = store.medicineById(d.medicineId)!;
            return d.recurrence.repeat == DoseRepeat.daily &&
                m.form == form &&
                m.quantityPerDose == quantity &&
                m.timing == timing;
          });
          if (identical &&
              collisions
                      .map(
                        (d) => (d.scheduledTime.hour, d.scheduledTime.minute),
                      )
                      .toSet()
                      .length ==
                  times.length) {
            return {
              'status': 'already scheduled',
              'medicine': name,
              'times': _timeLabels(times),
            };
          }
          return {
            'error': 'some requested times overlap an existing schedule; ask which schedule to keep',
          };
        }
        store.addScheduledMedicine(
          name: name,
          dosage: dosage,
          form: form,
          quantity: quantity,
          timing: timing,
          times: [
            for (final time in times) atTimeOn(store.now, time.$1, time.$2),
          ],
          memberName: patient.name,
          memberId: patient.id,
        );
        return {
          'status': 'added',
          'medicine': name,
          'dosage': dosage,
          'times': _timeLabels(times),
          'profile': patient.name,
        };
      case 'refill_medicine':
        final problem = _stockProblem(a);
        if (problem != null) return {'error': problem};
        final med = store.medicineById(_text(a['medicine_id']))!;
        final expiry = med.expiryDate;
        store.refillMedicine(med.id, amount: _int(a['amount'])!);
        if (a.containsKey('stock_before')) _refilledStock.add(med.id);
        return {
          'status': 'done',
          'pills_left': med.stockCount,
          'expiry_renewed': expiry != med.expiryDate,
          'expiry': DateFormat('yyyy-MM-dd').format(med.expiryDate),
        };
      case 'remove_medicine':
        final med = _ownedMedicine(a);
        if (med == null) {
          return {'error': 'choose the exact medicine and profile'};
        }
        store.deleteMedicine(med.id);
        return {'status': 'removed', 'medicine': med.name};
      case 'add_family_member':
        final name = '${a['name'] ?? ''}'.trim();
        if (name.isEmpty) return {'error': 'name is required'};
        store.addFamilyMember(
          name: name,
          relation: '${a['relation'] ?? 'Family'}'.trim(),
          age: _int(a['age']) ?? 0,
          condition: '${a['condition'] ?? 'General'}'.trim(),
          phone: '${a['phone'] ?? ''}'.trim(),
        );
        return {'status': 'added'};
      case 'get_diet_plans':
        return {
          'plans': [for (final p in store.personalDietPlans) _planJson(p)],
          'sample': _planJson(store.sampleDietPlan),
        };
      case 'get_health_profile':
        final me = store.familyMembers.where(store.isThisPhone).firstOrNull;
        return {
          'name': store.userName,
          'allergies': store.userAllergies,
          'blood_group': store.userBloodGroup,
          'notes': store.emergencyNotes,
          if (me != null) 'main_condition': me.primaryCondition,
          'family': [
            for (final m in store.familyMembers)
              {'name': m.name, 'condition': m.primaryCondition},
          ],
        };
      case 'save_diet_plan':
        final plan = _planFrom(a);
        if (plan == null) {
          return {
            'error':
                'a plan needs meals with items; ask the user what is missing',
          };
        }
        store.saveDietPlan(plan);
        return {'status': 'saved', 'plan_id': plan.id};
      case 'update_diet_meal':
        final change = _mealChange(a);
        if (change == null) {
          return {
            'error':
                'unknown plan or meal, or no items given; read the plans first',
          };
        }
        final (plan, meal, remove) = change;
        final meals = [
          for (final m in plan.meals)
            if (m.name.toLowerCase() != meal.name.toLowerCase()) m,
        ];
        if (!remove) {
          final at = plan.meals.indexWhere(
            (m) => m.name.toLowerCase() == meal.name.toLowerCase(),
          );
          meals.insert(at < 0 ? meals.length : at, meal);
        }
        store.saveDietPlan(plan.copyWith(meals: meals));
        return {'status': 'changed'};
      case 'open_diet_plan':
        openSheet = 'diet';
        return {'status': 'opening'};
    }
    return {'error': 'unknown action $name'};
  }

  ScheduledDose? _dose(Object? id) {
    for (final d in store.todaySchedule) {
      if (d.id == '$id') return d;
    }
    return null;
  }

  String? _addMedicineProblem(Map<String, dynamic> a) {
    for (final k in ['name', 'dosage']) {
      if (_text(a[k]).isEmpty || _text(a[k]).length > 120) {
        return '$k is missing or invalid; ask the user';
      }
    }
    if (_patient(a) == null) {
      return 'choose the exact family profile id; ask the user';
    }
    if (!MedicineForm.values.any((f) => f.value == a['form'])) {
      return 'form is missing or unknown; ask the user';
    }
    if (!MealTiming.values.any((t) => t.value == a['timing'])) {
      return 'timing is missing or unknown; ask the user';
    }
    final q = _int(a['quantity']);
    if (q == null || q <= 0) {
      return 'quantity is missing or invalid; ask the user';
    }
    if (a['repeat'] != null && a['repeat'] != 'daily') {
      return 'only a daily schedule is supported; ask the user';
    }
    if (_times(a) == null) {
      return 'provide one or more daily times in HH:MM; ask the user';
    }
    return null;
  }

  static int? _int(Object? v) => v is int ? v : int.tryParse('$v');

  static String _text(Object? value) => value is String ? value.trim() : '';

  ({String? id, String name, bool own})? _patient(Map<String, dynamic> a) {
    final id = _text(a['member_id']);
    final name = _text(a['member_name']);
    if (id.isEmpty && name.isEmpty) {
      return (id: store.thisPhoneProfile?.id, name: store.userName, own: true);
    }
    final matches = store.familyMembers
        .where(
          (m) => id.isNotEmpty
              ? m.id == id &&
                    (name.isEmpty || name.toLowerCase() == m.name.toLowerCase())
              : m.name.toLowerCase() == name.toLowerCase(),
        )
        .toList();
    if (matches.length != 1) {
      if (matches.isEmpty &&
          id.isEmpty &&
          store.thisPhoneProfile == null &&
          name.toLowerCase() == store.userName.toLowerCase()) {
        return (id: null, name: store.userName, own: true);
      }
      return null;
    }
    final member = matches.single;
    return (id: member.id, name: member.name, own: store.isThisPhone(member));
  }

  static Set<(int, int)>? _times(Map<String, dynamic> a) {
    final raw = a['times'] ?? [a['time']];
    if (raw is! List || raw.isEmpty || raw.length > 24) return null;
    final times = <(int, int)>{};
    for (final value in raw) {
      final time = _time(_text(value));
      if (time == null) return null;
      times.add(time);
    }
    return times;
  }

  static List<String> _timeLabels(Set<(int, int)> times) => [
    for (final (h, m) in times)
      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}',
  ]..sort();

  static (int, int)? _time(String s) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h > 23 || min > 59) return null;
    return (h, min);
  }
}
