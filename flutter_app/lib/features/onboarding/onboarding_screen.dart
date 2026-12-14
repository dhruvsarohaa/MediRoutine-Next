import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_logo.dart';
import '../../core/widgets/pill_button.dart';
import '../../store/app_store.dart';

/// First launch on a phone: who uses it. Name and age are needed; height, weight, health issues and
/// allergies are optional. Shown once, then the app opens.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  static const bloodGroups = [
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
    "Don't know",
  ];

  static const issues = [
    'Diabetes',
    'High BP',
    'Heart',
    'Thyroid',
    'Asthma',
    'Kidney',
    'Cholesterol',
  ];

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final AppStore _store = context.read<AppStore>();
  late final _name = TextEditingController(
    text: _store.onboarded ? _store.userName : '',
  );
  late final _age = TextEditingController(
    text: _store.userAge?.toString() ?? '',
  );
  late final _height = TextEditingController(
    text: _store.userHeightCm?.round().toString() ?? '',
  );
  late final _weight = TextEditingController(
    text: _store.userWeightKg?.round().toString() ?? '',
  );
  late final _email = TextEditingController(text: _store.userEmail);
  late final _phone = TextEditingController(text: _store.userPhone);
  late String _blood = _store.userBloodGroup;
  final _other = TextEditingController();
  final _allergies = TextEditingController();
  late final Set<String> _issues = {
    for (final c in _store.userConditions)
      if (OnboardingScreen.issues.contains(c)) c,
  };
  bool _none = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _name,
      _age,
      _height,
      _weight,
      _email,
      _phone,
      _other,
      _allergies,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final age = int.tryParse(_age.text.trim());
    final height = double.tryParse(_height.text.trim());
    final weight = double.tryParse(_weight.text.trim());
    final email = _email.text.trim();
    final phone = _phone.text.trim();
    final phoneDigits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    String? error;
    if (name.isEmpty) {
      error = 'Please enter your name.';
    } else if (age == null || age < 1 || age > 120) {
      error = 'Please enter your age (1 to 120).';
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      error = 'Please enter a valid email address.';
    } else if (phoneDigits.length < 10 || phoneDigits.length > 13) {
      error = 'Please enter a valid phone number (10 digits).';
    } else if (_height.text.trim().isNotEmpty &&
        (height == null || height < 50 || height > 250)) {
      error = 'Height looks wrong. Enter it in centimetres, for example 165.';
    } else if (_weight.text.trim().isNotEmpty &&
        (weight == null || weight < 10 || weight > 300)) {
      error = 'Weight looks wrong. Enter it in kilograms, for example 62.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final other = _other.text.trim();
    _store.completeOnboarding(
      name: name,
      age: age!,
      email: email,
      phone: phone,
      bloodGroup: _blood == "Don't know" ? '' : _blood,
      heightCm: height,
      weightKg: weight,
      conditions: _none ? const [] : [..._issues, if (other.isNotEmpty) other],
      allergies: _allergies.text.trim().isEmpty ? null : _allergies.text.trim(),
    );
    widget.onDone();
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: UiText(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Palette.of(context).secondary,
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String hint,
    String key, {
    bool number = false,
    bool email = false,
    bool phone = false,
  }) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.line),
      ),
      child: TextField(
        key: Key(key),
        controller: c,
        keyboardType: number
            ? TextInputType.number
            : email
            ? TextInputType.emailAddress
            : phone
            ? TextInputType.phone
            : TextInputType.text,
        inputFormatters: number
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
            : phone
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))]
            : null,
        autocorrect: !email,
        textCapitalization: number || email || phone
            ? TextCapitalization.none
            : TextCapitalization.words,
        decoration: InputDecoration.collapsed(hintText: uiCopy(context, hint)),
        style: TextStyle(fontSize: 16, color: p.text),
      ),
    );
  }

  Widget _chip(
    String label,
    bool selected,
    VoidCallback onTap, {
    String keyPrefix = 'onboarding-issue',
  }) {
    final p = Palette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        key: Key('$keyPrefix-$label'),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primaryRed.withValues(alpha: .12)
                : p.field,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? AppColors.primaryRed
                  : p.secondary.withValues(alpha: .2),
            ),
          ),
          child: UiText(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.primaryRed : p.text,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      backgroundColor: p.screen,
      body: SafeArea(
        child: ListView(
          key: const Key('onboarding'),
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Row(
              children: [
                const AppLogo(size: 48, shadow: false),
                const SizedBox(width: 12),
                Expanded(
                  child: UiText(
                    'Welcome to MediRoutine',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            UiText(
              'Tell us about the person using this phone. It sets up your own medicines, reminders and diet plan.',
              style: TextStyle(fontSize: 14, color: p.secondary),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('onboarding-privacy-policy'),
                onPressed: () => openReferenceUri(
                  context,
                  Uri.parse(AppConfig.privacyPolicyUrl),
                ),
                child: const UiText('Privacy Policy'),
              ),
            ),
            const SizedBox(height: 8),
            _label('YOUR NAME'),
            _field(_name, 'e.g. Sarita Devi', 'onboarding-name'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('AGE'),
                      _field(_age, 'Years', 'onboarding-age', number: true),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('HEIGHT (CM)'),
                      _field(
                        _height,
                        'Optional',
                        'onboarding-height',
                        number: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('WEIGHT (KG)'),
                      _field(
                        _weight,
                        'Optional',
                        'onboarding-weight',
                        number: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _label('EMAIL'),
            _field(_email, 'name@example.com', 'onboarding-email', email: true),
            const SizedBox(height: 16),
            _label('PHONE NUMBER'),
            _field(
              _phone,
              '10-digit mobile number',
              'onboarding-phone',
              phone: true,
            ),
            const SizedBox(height: 16),
            _label('BLOOD GROUP'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in OnboardingScreen.bloodGroups)
                  _chip(
                    g,
                    _blood == g,
                    () => setState(() => _blood = _blood == g ? '' : g),
                    keyPrefix: 'onboarding-blood',
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _label('HEALTH ISSUES'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final issue in OnboardingScreen.issues)
                  _chip(
                    issue,
                    !_none && _issues.contains(issue),
                    () => setState(() {
                      _none = false;
                      _issues.contains(issue)
                          ? _issues.remove(issue)
                          : _issues.add(issue);
                    }),
                  ),
                _chip(
                  'None',
                  _none,
                  () => setState(() {
                    _none = !_none;
                    if (_none) _issues.clear();
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _field(_other, 'Anything else? (optional)', 'onboarding-other'),
            const SizedBox(height: 16),
            _label('ALLERGIES'),
            _field(
              _allergies,
              'e.g. Penicillin, peanuts (optional)',
              'onboarding-allergies',
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              UiText(
                _error!,
                key: const Key('onboarding-error'),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.primaryRed,
                ),
              ),
            ],
            const SizedBox(height: 24),
            PillButton(
              key: const Key('onboarding-continue'),
              label: 'Continue',
              foreground: Colors.white,
              gradient: AppColors.heroRedGradient,
              padding: const EdgeInsets.symmetric(vertical: 16),
              fontSize: 16,
              onTap: _submit,
            ),
            const SizedBox(height: 10),
            UiText(
              'Saved on this phone. Some details may be sent when you use Family Sync or Ask Voice.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.secondary),
            ),
          ],
        ),
      ),
    );
  }
}
