part of 'agent_tools.dart';

enum BenefitVoicePanel { policy, addPolicy, comparison, scheme, savings, diet }

typedef BenefitVoiceRequest = ({
  BenefitVoicePanel panel,
  String? family,
  String? owner,
  String? id,
  String? memberId,
  Map<String, String> policy,
  InsuranceComparisonInputs? comparison,
});

extension BenefitVoiceActions on AgentTools {
  bool isBenefitAction(String name) => const {
    'insurance_policy',
    'compare_insurance',
    'govt_scheme',
    'medicine_savings',
    'diet_plan',
  }.contains(name);

  Future<Map<String, Object?>> runBenefitAction(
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
    await loadMedicineEvidence(question);
    if (!inScope()) return {'status': 'cancelled'};

    bool named(String name) => _benefitNamed(question, name);
    String field(String name) => AgentTools._text(arguments[name]);

    Map<String, Object?> present(
      BenefitVoicePanel panel, {
      String? id,
      String? memberId,
      Map<String, String> policy = const {},
      InsuranceComparisonInputs? comparison,
    }) {
      benefitRequest = (
        panel: panel,
        family: family,
        owner: owner,
        id: id,
        memberId: memberId,
        policy: policy,
        comparison: comparison,
      );
      openSheet = 'benefit_action';
      return {
        'status': panel == BenefitVoicePanel.addPolicy
            ? 'opening the policy form for review'
            : 'opening the requested screen',
      };
    }

    final operation = field('operation');
    switch (tool) {
      case 'govt_scheme':
        final spoken = store.govtSchemes
            .where(
              (scheme) => [
                scheme.name,
                scheme.acronym,
                ...?_schemeAliases[scheme.acronym],
              ].any(named),
            )
            .toList();
        if (spoken.length > 1) {
          return {'error': 'Choose one government scheme to open.'};
        }
        final scheme =
            spoken.singleOrNull ??
            (named('ayushman') || named('ayushmaan') || named('आयुष्मान')
                ? store.govtSchemes
                      .where((s) => s.acronym == 'AB-PMJAY')
                      .firstOrNull
                : null);
        final requested = field('name');
        if (requested.isNotEmpty &&
            (scheme == null ||
                ![
                  scheme.name,
                  scheme.acronym,
                  ...?_schemeAliases[scheme.acronym],
                  if (scheme.acronym == 'AB-PMJAY') ...[
                    'Ayushman',
                    'Ayushmaan',
                  ],
                ].any(
                  (label) =>
                      _benefitNamed(label, requested) ||
                      _benefitNamed(requested, label),
                ))) {
          return {'error': 'Choose a government scheme from the directory.'};
        }
        return present(BenefitVoicePanel.scheme, id: scheme?.acronym);
      case 'medicine_savings':
        final query = field('medicine');
        if (query.length > 80 || (query.isNotEmpty && !named(query))) {
          return {
            'error': 'Say the medicine name to filter the savings guide.',
          };
        }
        final profileQuestion = query.isEmpty
            ? question
            : question.replaceFirst(
                RegExp(
                  '\\bfor\\s+${RegExp.escape(query)}',
                  caseSensitive: false,
                ),
                '',
              );
        final patient = await _vaultPatient(
          arguments,
          profileQuestion,
          confirm,
          inScope,
          verifyLocalizedProfile: true,
        );
        if (!inScope()) return {'status': 'cancelled'};
        if (patient == null) {
          return {'error': 'Choose the exact patient profile.'};
        }
        return present(
          BenefitVoicePanel.savings,
          id: query,
          memberId: patient.$1.isEmpty ? null : patient.$1,
        );
      case 'compare_insurance':
        final comparison = _comparisonInputs(arguments, question);
        if (comparison == null) {
          return {
            'error': 'Say the age and family size, annual budget, and each plan name with its annual rupee quote. The quote form accepts missing fields.',
          };
        }
        return present(BenefitVoicePanel.comparison, comparison: comparison);
      case 'insurance_policy':
        final fields = <String, String>{
          for (final key in ['insurer', 'number', 'plan', 'holder', 'sum'])
            if (field(key).isNotEmpty) key: field(key),
        };
        if (operation == 'add') {
          final prefill = <String, String>{
            for (final entry in fields.entries)
              if (entry.value.length <= 100 &&
                  (entry.key == 'number'
                      ? _policyNumberMentioned(question, entry.value)
                      : named(entry.value)))
                entry.key: entry.value,
          };
          final insurer = prefill['insurer'];
          final number = prefill['number'];
          final holder = prefill['holder'];
          if (insurer == null ||
              number == null ||
              holder == null ||
              prefill.length != fields.length) {
            return present(BenefitVoicePanel.addPolicy, policy: prefill);
          }
          bool policyExists() => store.insurancePolicies.any(
            (p) =>
                p.insurerName.toLowerCase() == insurer.toLowerCase() &&
                p.policyNumber.toLowerCase() == number.toLowerCase(),
          );
          if (policyExists()) return {'error': 'This policy is already saved.'};
          final label = [
            insurer,
            number,
            holder,
            prefill['plan'],
            prefill['sum'],
          ].nonNulls.join(' · ');
          if (!await confirm('Save insurance policy $label?') || !inScope()) {
            return {'status': 'cancelled'};
          }
          if (policyExists()) return {'error': 'This policy is already saved.'};
          store.addInsurancePolicy(
            HealthInsurancePolicy.reference(
              insurer: insurer,
              number: number,
              holder: holder,
              plan: prefill['plan'] ?? '',
              sum: prefill['sum'] ?? '',
            ),
          );
          return {'status': 'done'};
        }
        final policies = store.insurancePolicies;
        final numbers = policies
            .where((p) => _policyNumberMentioned(question, p.policyNumber))
            .toList();
        final plans = policies.where((p) => named(p.planName)).toList();
        final names = policies.where((p) => named(p.insurerName)).toList();
        final candidates = numbers.isNotEmpty
            ? numbers
            : plans.isNotEmpty
            ? plans
            : names;
        final holders = candidates
            .where((p) => named(p.policyHolderName))
            .toList();
        final policy = (holders.isEmpty ? candidates : holders).singleOrNull;
        if (operation == 'open' && fields.isEmpty && candidates.isEmpty) {
          return present(BenefitVoicePanel.policy);
        }
        if (policy == null ||
            {
              'insurer': policy.insurerName,
              'number': policy.policyNumber,
              'plan': policy.planName,
              'holder': policy.policyHolderName,
            }.entries.any(
              (entry) =>
                  fields[entry.key] != null &&
                  fields[entry.key]!.toLowerCase() != entry.value.toLowerCase(),
            )) {
          return {
            'error': 'Choose the exact saved policy by name or policy number.',
          };
        }
        if (operation == 'open') {
          return present(BenefitVoicePanel.policy, id: policy.id);
        }
        if (operation != 'remove') {
          return {'error': 'Unknown insurance action.'};
        }
        final original = jsonEncode(policy.toJson());
        final tail = policy.policyNumber.length > 4
            ? policy.policyNumber.substring(policy.policyNumber.length - 4)
            : policy.policyNumber;
        final label = [
          policy.insurerName,
          policy.planName,
          policy.policyHolderName,
          '••$tail',
        ].where((text) => text.isNotEmpty).join(' · ');
        if (!await confirm('Remove saved policy $label?') ||
            !inScope() ||
            !store.insurancePolicies.any(
              (p) => p.id == policy.id && jsonEncode(p.toJson()) == original,
            )) {
          return {'status': 'cancelled'};
        }
        store.deleteInsurancePolicy(policy.id);
        return {'status': 'done'};
      case 'diet_plan':
        final id = field('plan_id');
        final title = field('title');
        final member = field('member');
        final plans = store.personalDietPlans;
        final sample = store.sampleDietPlan;
        final titled = plans.where((p) => named(p.title)).toList();
        final namedMembers = plans.where((p) => named(p.memberName)).toList();
        if (operation == 'open' &&
            titled.isEmpty &&
            namedMembers.isEmpty &&
            named(sample.title) &&
            (id.isEmpty || id == 'sample' || id == PersonalDietPlan.sampleId) &&
            member.isEmpty) {
          return present(BenefitVoicePanel.diet, id: PersonalDietPlan.sampleId);
        }
        final own = RegExp(
          r'\bmy (?:personal )?diet plan\b',
          caseSensitive: false,
        ).hasMatch(question);
        final entries = titled.isNotEmpty
            ? titled
            : namedMembers.isNotEmpty
            ? namedMembers
            : own
            ? plans
                  .where(
                    (p) =>
                        p.memberName.toLowerCase() ==
                        store.userName.toLowerCase(),
                  )
                  .toList()
            : <PersonalDietPlan>[];
        final plan = entries.singleOrNull;
        if (operation == 'open' &&
            id.isEmpty &&
            title.isEmpty &&
            member.isEmpty &&
            !own &&
            entries.isEmpty) {
          return present(BenefitVoicePanel.diet);
        }
        if (plan == null ||
            (id.isNotEmpty && id != plan.id) ||
            (title.isNotEmpty && !_benefitNamed(plan.title, title)) ||
            (member.isNotEmpty && !_benefitNamed(plan.memberName, member)) ||
            (namedMembers.isNotEmpty &&
                !namedMembers.any((p) => p.id == plan.id)) ||
            (titled.isEmpty &&
                store.familyMembers
                        .where(
                          (m) =>
                              m.name.toLowerCase() ==
                              plan.memberName.toLowerCase(),
                        )
                        .length >
                    1)) {
          return {'error': 'Choose the exact saved diet plan by title.'};
        }
        if (operation == 'open') {
          return present(BenefitVoicePanel.diet, id: plan.id);
        }
        if (operation != 'remove') {
          return {'error': 'Unknown diet plan action.'};
        }
        if (!await confirm(
              'Remove diet plan ${plan.title} · ${plan.memberName}?',
            ) ||
            !inScope() ||
            store.dietPlanById(plan.id) != plan) {
          return {'status': 'cancelled'};
        }
        store.deleteDietPlan(plan.id);
        return {'status': 'done'};
    }
    return {'error': 'Unknown action.'};
  }
}

const _schemeAliases = {
  'AB-PMJAY': [
    'PMJAY',
    'PM JAY',
    'Pradhan Mantri Jan Arogya Yojana',
    'प्रधानमंत्री जन आरोग्य योजना',
  ],
  'Vay Vandana': [
    'Vaya Vandana',
    'वय वंदना',
    'Ayushman 70 plus',
    'Ayushman senior card',
  ],
  'PMBJP': ['Jan Aushadhi', 'Janaushadhi', 'जन औषधि'],
  'ESI': ['ESIC', 'Employees State Insurance'],
  'JSY': ['Janani Suraksha', 'जननी सुरक्षा योजना'],
  'ABHA': ['Health Account', 'आभा'],
};

String _benefitText(String text) =>
    normalizeVoiceText(text)
        .replaceAll(RegExp(r'[-–—:]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

bool _benefitNamed(String question, String name) =>
    name.trim().isNotEmpty &&
    (mentionsProfile(_benefitText(question), _benefitText(name)) ||
        mentionsLocalizedLabel(question, name) ||
        mentionsLocalizedVaultName(question, name));

bool _policyNumberMentioned(String question, String number) =>
    number.isNotEmpty &&
    RegExp(
      '(?<![a-z0-9_-])${RegExp.escape(normalizeVoiceText(number))}(?![a-z0-9_-])',
    ).hasMatch(normalizeVoiceText(question));

InsuranceComparisonInputs? _comparisonInputs(
  Map<String, dynamic> args,
  String question,
) {
  final text = normalizeVoiceText(question)
      .replaceAll(':', ' ')
      .replaceAll('-year-old', ' year old')
      .replaceAll(RegExp(r'(?<=\d),(?=\d{2,3}(?:\D|$))'), '');
  int? number(String key, int low, int high) {
    final raw = args[key];
    return raw is int && raw >= low && raw <= high ? raw : null;
  }

  final age = number('age', 18, 120);
  final adults = number('adults', 1, 99);
  final children = number('children', 0, 99);
  final budget = number('budget', 1, 99999999);
  if ((args['age'] != null &&
          (age == null ||
              !RegExp(
                '(?:\\bage(?:d)?\\s+|उम्र\\s+|वय\\s+)$age(?![0-9])|(?<![0-9])$age\\s*(?:years?(?: old)?|yrs?|साल|वर्ष)',
              ).hasMatch(text))) ||
      (args['adults'] != null &&
          (adults == null ||
              !_saidHouseholdCount(
                text,
                adults,
                r'adults?|वयस्क|प्रौढ|প্রাপ্তবয়স্ক|ਬਾਲਗ|પુખ્ત|பெரியவர்கள்|పెద్దలు|ವಯಸ್ಕರು|മുതിർന്നവർ',
              ))) ||
      (args['children'] != null &&
          (children == null ||
              !_saidHouseholdCount(
                text,
                children,
                r'(?:dependent\s+)?(?:children|child|kids?)|बच्चे|मुलं|শিশু|ਬੱਚੇ|બાળકો|குழந்தைகள்|పిల్లలు|ಮಕ್ಕಳು|കുട്ടികൾ',
              ))) ||
      (args['budget'] != null &&
          (budget == null ||
              !_spokenMoney(
                text,
                r'budget|under|बजट|बजेट|বাজেট|ਬਜਟ|બજેટ|பட்ஜெட்|బడ్జెట్|ಬಜೆಟ್|ബജറ്റ്',
                budget,
              )))) {
    return null;
  }

  final floater =
      RegExp(r'\bfamily(?: floater| cover| insurance)\b|फैमिली|परिवार|कुटुंब')
          .hasMatch(text) ||
      (adults ?? 0) + (children ?? 0) >= 2;
  if (args['floater'] == true && !floater) return null;
  final quotes = <String, int>{};
  final rawQuotes = args['quotes'];
  if (rawQuotes != null) {
    if (rawQuotes is! List ||
        rawQuotes.length > insurancePlans.length ||
        RegExp(
          r'\bmonthly\b|\bper month\b|मासिक|प्रति माह|মাসিক|ਮਹੀਨਾਵਾਰ|માસિક|மாதாந்திர|నెలవారీ|ಮಾಸಿಕ|പ്രതിമാസ',
        ).hasMatch(text) ||
        (rawQuotes.isNotEmpty &&
            !RegExp(
              r'\bannual(?:ly)?\b|\byearly\b|\bper year\b|वार्षिक|सालाना|বার্ষিক|ਸਾਲਾਨਾ|વાર્ષિક|வருடாந்திர|ஆண்டு|వార్షిక|ವಾರ್ಷಿಕ|വാർഷിക',
            ).hasMatch(text))) {
      return null;
    }
    for (final row in rawQuotes) {
      if (row is! Map || row['annual'] is! int || row['plan'] is! String) {
        return null;
      }
      final amount = row['annual'] as int;
      final name = _benefitText(row['plan'] as String);
      final plan = insurancePlans.where((p) {
        final full = _benefitText(p.name);
        return name == full || name == full.replaceFirst(RegExp(r'^my '), '');
      }).singleOrNull;
      if (plan == null ||
          amount < 1 ||
          amount > 99999999 ||
          quotes.containsKey(plan.name)) {
        return null;
      }
      final label = RegExp.escape(
        _benefitText(plan.name).replaceFirst(RegExp(r'^my '), ''),
      );
      if (!_spokenMoney(text, label, amount)) return null;
      quotes[plan.name] = amount;
    }
  }
  return (
    floater: floater,
    age: age,
    adults: adults,
    children: children,
    budget: budget,
    quotes: quotes,
  );
}

bool _saidHouseholdCount(String text, int count, String label) {
  const words = [
    'zero|no',
    'one|एक',
    'two|दो|दोन',
    'three|तीन',
    'four|चार',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
  ];
  final value = count < words.length ? '$count|${words[count]}' : '$count';
  return RegExp(
    '(?<![\\p{L}\\p{M}0-9])(?:$value)\\s+(?:$label)(?![\\p{L}\\p{M}0-9])',
    unicode: true,
  ).hasMatch(text);
}

bool _spokenMoney(String text, String label, int amount) {
  final matches = RegExp(
    '${r'(?<![\p{L}\p{M}\d])(?:'}$label'
    r')(?![\p{L}\p{M}\d])'
    r'\s*(?:(?:of|is|at|quoted|quote|annual|premium|was|का|की)\s+)*'
    r'(?:₹\s*|rs\.?\s*|inr\s*)?(\d+(?:\.\d+)?)\s*(lakh|lac|thousand|k|लाख|हजार)?(?![\d\p{L}\p{M}]|\.\d)',
    unicode: true,
  ).allMatches(text);
  final figures = matches
      .map(
        (m) =>
            double.parse(m[1]!) *
            (switch (m[2]) {
              'lakh' || 'lac' || 'लाख' => 100000,
              'thousand' || 'k' || 'हजार' => 1000,
              _ => 1,
            }),
      )
      .toSet();
  return figures.length == 1 && figures.single == amount;
}
