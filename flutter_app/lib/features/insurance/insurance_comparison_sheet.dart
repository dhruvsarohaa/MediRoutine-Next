import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/i18n/ui_text.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../store/app_store.dart';
import 'insurance_plan_catalog.dart';

class InsuranceComparisonSheet extends StatefulWidget {
  const InsuranceComparisonSheet({super.key, this.launcher, this.initial});

  final Future<bool> Function(Uri)? launcher;
  final InsuranceComparisonInputs? initial;

  @override
  State<InsuranceComparisonSheet> createState() =>
      _InsuranceComparisonSheetState();
}

class _InsuranceComparisonSheetState extends State<InsuranceComparisonSheet> {
  late final _age = TextEditingController(
    text:
        (widget.initial?.age ?? context.read<AppStore>().userAge)?.toString() ??
        '',
  );
  late final _adults = TextEditingController(
    text: widget.initial?.adults?.toString() ?? '2',
  );
  late final _children = TextEditingController(
    text: widget.initial?.children?.toString() ?? '0',
  );
  late final _budget = TextEditingController(
    text: widget.initial?.budget?.toString(),
  );
  late final _premiums = <String, int>{...?widget.initial?.quotes};
  final _inr = NumberFormat.decimalPattern('en_IN');
  late bool _floater = widget.initial?.floater ?? false;
  int _revision = 0;

  @override
  void dispose() {
    for (final controller in [_age, _adults, _children, _budget]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _newComparison() {
    _premiums.clear();
    _revision++;
  }

  Future<void> _open(String url) =>
      openReferenceUri(context, Uri.parse(url), launcher: widget.launcher);

  InputDecoration _fieldDecoration(String label) => InputDecoration(
    labelText: uiCopy(context, label),
    border: const OutlineInputBorder(),
  );

  Widget _numberField({
    required String key,
    required String label,
    required TextEditingController controller,
    required int maxLength,
    bool changesCoverage = true,
  }) => TextField(
    key: ValueKey(key),
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(maxLength),
    ],
    decoration: _fieldDecoration(label),
    onChanged: (_) => setState(() {
      if (changesCoverage) _newComparison();
    }),
  );

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final age = int.tryParse(_age.text);
    final adults = _floater ? int.tryParse(_adults.text) : 1;
    final children = _floater ? int.tryParse(_children.text) : 0;
    final budget = int.tryParse(_budget.text);
    final hasProfile =
        age != null &&
        age >= 18 &&
        age <= 120 &&
        adults != null &&
        adults > 0 &&
        children != null &&
        (!_floater || adults + children >= 2);
    final plans = hasProfile
        ? insurancePlans
              .where(
                (plan) => plan.matches(
                  adultAge: age,
                  adults: adults,
                  children: children,
                  floater: _floater,
                ),
              )
              .toList()
        : const <InsurancePlan>[];
    final entered =
        insurancePlans
            .where((plan) => _premiums.containsKey(plan.name))
            .toList()
          ..sort((a, b) => _premiums[a.name]!.compareTo(_premiums[b.name]!));
    return ReferenceSheet(
      title: 'Compare health insurance',
      icon: Icons.shield_outlined,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final floater in [false, true])
                      ChoiceChip(
                        label: UiText(
                          floater ? 'Family floater' : 'Individual',
                        ),
                        selected: _floater == floater,
                        onSelected: (_) => setState(() {
                          if (_floater == floater) return;
                          _floater = floater;
                          _newComparison();
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _numberField(
                  key: 'insurance-age',
                  label: _floater ? 'Oldest adult’s age' : 'Age to insure',
                  controller: _age,
                  maxLength: 3,
                ),
                if (_floater) ...[
                  const SizedBox(height: 12),
                  _numberField(
                    key: 'insurance-adults',
                    label: 'Adults',
                    controller: _adults,
                    maxLength: 2,
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                    key: 'insurance-children',
                    label: 'Dependent children',
                    controller: _children,
                    maxLength: 2,
                  ),
                ],
                const SizedBox(height: 12),
                _numberField(
                  key: 'insurance-budget',
                  label: 'Annual budget (₹, optional)',
                  controller: _budget,
                  maxLength: 8,
                  changesCoverage: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (entered.length >= 2) ...[
            Text(
              '${uiCopy(context, 'Lowest entered annual quote')}\n'
              '${entered.first.name} · ₹${_inr.format(_premiums[entered.first.name])}',
            ),
            const SizedBox(height: 8),
          ],
          for (final plan in entered.where(
            (plan) => !plans.contains(plan),
          )) ...[
            Text('${plan.name} · ₹${_inr.format(_premiums[plan.name])}'),
            if (budget != null && budget > 0)
              UiText(
                _premiums[plan.name]! <= budget
                    ? 'Within your annual budget'
                    : 'Above your annual budget',
              ),
            const SizedBox(height: 8),
          ],
          if (!hasProfile)
            const UiText(
              'Enter an adult age from 18 to 120 and, for family cover, at least two people.',
            )
          else if (plans.isEmpty)
            const UiText(
              'No plans in this comparison match the ages and family size entered.',
            )
          else ...[
            const UiText(
              'Plans to compare',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            UiText(
              'Check each person’s eligibility and your hospital network with the insurer. Request quotes for the same cover and term.',
              style: TextStyle(color: p.secondary),
            ),
            const SizedBox(height: 12),
            for (final plan in plans)
              Padding(
                key: ValueKey(plan.name),
                padding: const EdgeInsets.only(bottom: 10),
                child: _planCard(plan, budget),
              ),
          ],
          const SizedBox(height: 12),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const UiText(
                  'Policyholder reviews',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const UiText('Verified policyholder reviews are unavailable.'),
                TextButton(
                  onPressed: () => _open(
                    'https://irdai.gov.in/handbook-of-indian-insurance',
                  ),
                  child: const UiText('IRDAI insurance statistics'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _planCard(InsurancePlan plan, int? budget) {
    final p = Palette.of(context);
    final premium = _premiums[plan.name];
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UiText(plan.insurer, style: TextStyle(color: p.secondary)),
          UiText(
            plan.name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          UiText(plan.note),
          const SizedBox(height: 6),
          if (plan.publishedPremium case final published?)
            UiText(published, style: TextStyle(color: p.secondary)),
          Text(
            'UIN ${plan.uin}',
            style: TextStyle(fontSize: 11, color: p.secondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              PillButton(
                key: ValueKey('quote-${plan.name}'),
                label: 'Get insurer quote',
                icon: Icons.open_in_new,
                foreground: AppColors.onAccent,
                background: AppColors.primaryRed,
                onTap: () => _open(plan.productUrl),
              ),
              TextButton(
                onPressed: () => _open(plan.termsUrl),
                child: const UiText('Policy terms'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey('premium-${plan.name}-$_revision'),
            initialValue: premium?.toString() ?? '',
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(8),
            ],
            decoration: _fieldDecoration('Annual quote you received (₹)'),
            onChanged: (text) => setState(() {
              final amount = int.tryParse(text);
              if (amount == null || amount <= 0) {
                _premiums.remove(plan.name);
              } else {
                _premiums[plan.name] = amount;
              }
            }),
          ),
          if (premium != null && budget != null && budget > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: UiText(
                premium <= budget
                    ? 'Within your annual budget'
                    : 'Above your annual budget',
              ),
            ),
        ],
      ),
    );
  }
}
