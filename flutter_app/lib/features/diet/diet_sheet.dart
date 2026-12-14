import 'package:mediroutine/core/i18n/ui_text.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/diet_plan.dart';
import '../../models/welfare.dart';
import '../../store/app_store.dart';
import '../../store/welfare_seed_data.dart';
import '../voice/voice_assistant_sheet.dart';

Future<void> showDietPlan(BuildContext context, {String? planId}) =>
    showIosSheet(context, (_) => DietPlanSheet(initialPlanId: planId));

/// DietPlanView.swift:3-262, source examples with no personalized nutrition advice.
class DietPlanSheet extends StatefulWidget {
  const DietPlanSheet({super.key, this.initialPlanId});
  final String? initialPlanId;
  @override
  State<DietPlanSheet> createState() => _DietPlanSheetState();
}

class _DietPlanSheetState extends State<DietPlanSheet> {
  int condition = 0;

  late int tab = widget.initialPlanId == PersonalDietPlan.sampleId ? 1 : 0;
  late String? selectedPlanId = widget.initialPlanId;
  static const conditions = [
    'Diabetes & Cardiac',
    'Low-Sodium BP',
    'Digestive & GERD',
  ];
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final store = context.watch<AppStore>();
    final meals = store.dietMealPlans;
    final mine = store.personalDietPlans;
    return ReferenceSheet(
      title: 'Diet Plan',
      icon: Icons.restaurant,
      accent: AppColors.alertOrange,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _Segmented(
            labels: const ['Your plan', 'Sample plan'],
            selected: tab,
            keyPrefix: 'diet-tab',
            onSelect: (i) => setState(() => tab = i),
          ),
          const SizedBox(height: 14),
          if (tab == 0) ...[
            _WaterLog(store: store),
            const SizedBox(height: 14),
            ..._yourPlan(context, store, mine),
          ] else
            ..._sample(context, p, store, meals),
        ],
      ),
    );
  }

  List<Widget> _yourPlan(
    BuildContext context,
    AppStore store,
    List<PersonalDietPlan> mine,
  ) {
    if (mine.isEmpty) {
      return [
        GlassPanel(
          key: const Key('diet-empty'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const UiText(
                'No personal plan yet',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              UiText(
                'Tap Ask Voice and say, for example, "make me a protein-rich diet plan". It asks '
                'about your food, likes, dislikes and allergies, then makes a plan for you.',
                style: TextStyle(
                  fontSize: 13,
                  color: Palette.of(context).secondary,
                ),
              ),
              const SizedBox(height: 12),
              _askVoiceButton(context),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const ReviewText(PersonalDietPlan.safetyNote),
      ];
    }
    final plan = mine.firstWhere(
      (p) => p.id == selectedPlanId,
      orElse: () => mine.firstWhere(
        (p) => p.memberName.toLowerCase() == store.userName.toLowerCase(),
        orElse: () => mine.first,
      ),
    );
    return [
      if (mine.length > 1) ...[
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final candidate in mine)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PillButton(
                    key: Key('diet-member-${candidate.memberName}'),
                    label: candidate.memberName,
                    foreground: candidate.id == plan.id
                        ? AppColors.onAccent
                        : Palette.of(context).text,
                    background: candidate.id == plan.id
                        ? AppColors.alertOrange
                        : Palette.of(context).secondary.withValues(alpha: .12),
                    onTap: () => setState(() => selectedPlanId = candidate.id),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      _PlanHeader(plan: plan),
      const SizedBox(height: 16),
      for (final meal in plan.meals)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _PlanMealCard(meal: meal),
        ),
      _voiceHint(context),
      const SizedBox(height: 12),
      const ReviewText(PersonalDietPlan.safetyNote),
    ];
  }

  Widget _askVoiceButton(BuildContext context) => PillButton(
    key: const Key('diet-ask-voice'),
    label: 'Ask Voice',
    icon: Icons.graphic_eq,
    foreground: AppColors.onAccent,
    background: AppColors.alertOrange,
    onTap: () => showVoiceAssistant(context),
  );

  Widget _voiceHint(BuildContext context) => GlassPanel(
    child: Row(
      children: [
        Expanded(
          child: UiText(
            'Change it by voice: "make dinner lighter", "no paneer", "add a snack".',
            style: TextStyle(
              fontSize: 12,
              color: Palette.of(context).secondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        _askVoiceButton(context),
      ],
    ),
  );

  List<Widget> _sample(
    BuildContext context,
    Palette p,
    AppStore store,
    List<DietMealPlan> meals,
  ) {
    final edited = store.dietPlans.where((x) => x.isSample).firstOrNull;
    return [
      Container(
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.secondary.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          children: [
            for (var i = 0; i < conditions.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: condition == i,
                  child: GestureDetector(
                    key: Key('diet-condition-$i'),
                    onTap: () => setState(() => condition = i),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: condition == i ? p.card : null,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: UiText(
                            conditions[i],
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: condition == i
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const ReviewText('Source nutrition examples; unverified.'),
      const SizedBox(height: 12),
      GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('SOURCE MACRO EXAMPLE (medical review)'),
            const SizedBox(height: 5),
            const UiText(
              '1,850 kcal / day (source example)',
              style: TextStyle(fontSize: 12, color: AppColors.alertOrange),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final item in [
                  ('Carbs', '210g', '45%', AppColors.alertOrange),
                  ('Protein', '85g', '25%', AppColors.neonGreen),
                  ('Fats', '45g', '20%', AppColors.cyberCyan),
                  ('Fiber', '38g', 'High', AppColors.quantumPurple),
                ])
                  Expanded(child: _MacroTile(item: item)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.medical_information,
                  color: AppColors.cyberCyan,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: UiText(
                    '${conditions[condition]} source notes (medical review)',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final note in kDietNotes[condition])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ReviewText(note),
              ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      SectionLabel(
        edited == null
            ? 'SOURCE MEAL EXAMPLES (medical review)'
            : 'SAMPLE MEALS, CHANGED WITH ASK VOICE (medical review)',
      ),
      const SizedBox(height: 12),
      if (edited == null)
        for (final meal in meals)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _MealCard(meal: meal),
          )
      else
        for (final meal in edited.meals)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _PlanMealCard(meal: meal),
          ),
      _voiceHint(context),
      const SizedBox(height: 16),
      GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const UiText(
              'Source medicine & food notes (medical review)',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            for (final note in kFoodNotes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ReviewText('Source note (unverified): $note'),
              ),
          ],
        ),
      ),
    ];
  }
}

/// Two-option switch in the sheet's existing style.
class _WaterLog extends StatelessWidget {
  const _WaterLog({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) => GlassPanel(
    child: Row(
      children: [
        const Icon(Icons.water_drop, color: AppColors.cyberCyan),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('Water logged today'),
              UiText(
                '${store.waterLoggedTodayMl} mL',
                key: const Key('diet-water-total'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
        PillButton(
          key: const Key('diet-log-water'),
          label: '250 mL',
          icon: Icons.add,
          foreground: AppColors.onAccent,
          background: AppColors.cyberCyan,
          onTap: store.logGlassOfWater,
        ),
      ],
    ),
  );
}

class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.labels,
    required this.selected,
    required this.onSelect,
    required this.keyPrefix,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final String keyPrefix;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      height: 34,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.secondary.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected == i,
                child: GestureDetector(
                  key: Key('$keyPrefix-$i'),
                  onTap: () => onSelect(i),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected == i ? p.card : null,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: UiText(
                      labels[i],
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected == i
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Title, who it is for, preferences and the estimated daily totals.
class _PlanHeader extends StatelessWidget {
  const _PlanHeader({required this.plan});
  final PersonalDietPlan plan;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final tags = [
      plan.dietType,
      plan.goal,
      plan.cuisine,
    ].where((t) => t.trim().isNotEmpty);
    Widget row(String label, List<String> values) => values.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${uiCopy(context, label)}: ',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: values.join(', ')),
                ],
              ),
              style: TextStyle(fontSize: 12, color: p.text),
            ),
          );
    return GlassPanel(
      key: const Key('diet-plan-header'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.title,
            key: const Key('diet-plan-title'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 2),
          UiText(
            'For ${plan.memberName} · made with Ask Voice',
            style: TextStyle(fontSize: 12, color: p.secondary),
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.alertOrange.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: UiText(
                      t,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.alertOrange,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          row('Likes', plan.likes),
          row('Avoids', plan.dislikes),
          row('Allergies', plan.allergies),
          if (plan.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              plan.notes,
              style: TextStyle(fontSize: 12, color: p.secondary),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MacroTile(
                  item: (
                    'Calories',
                    plan.totalKcal == null ? '-' : '~${plan.totalKcal}',
                    'estimate',
                    AppColors.alertOrange,
                  ),
                ),
              ),
              Expanded(
                child: _MacroTile(
                  item: (
                    'Protein',
                    plan.totalProteinG == null
                        ? '-'
                        : '~${plan.totalProteinG} g',
                    'estimate',
                    AppColors.neonGreen,
                  ),
                ),
              ),
              Expanded(
                child: _MacroTile(
                  item: (
                    'Meals',
                    '${plan.meals.length}',
                    'per day',
                    AppColors.cyberCyan,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One meal of a plan, in the same style as the source meal cards.
class _PlanMealCard extends StatelessWidget {
  const _PlanMealCard({required this.meal});
  final PlanMeal meal;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final n = meal.name.toLowerCase();
    final (IconData icon, Color color) = n.contains('breakfast')
        ? (Icons.local_cafe, AppColors.alertOrange)
        : n.contains('snack')
        ? (Icons.eco, AppColors.neonGreen)
        : n.contains('dinner')
        ? (Icons.nightlight_round, AppColors.quantumPurple)
        : (Icons.restaurant, AppColors.cyberCyan);
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: color.withValues(alpha: .18),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      '${meal.name.toUpperCase()}${meal.time.isEmpty ? '' : ' • ${meal.time}'}',
                      style: mono(10, FontWeight.bold, color),
                    ),
                    UiText(
                      meal.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (meal.kcal != null)
                    UiText(
                      '~${meal.kcal} kcal',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  if (meal.proteinG != null)
                    UiText(
                      '~${meal.proteinG} g protein',
                      style: const TextStyle(
                        fontSize: 10,
                        color: AppColors.neonGreen,
                      ),
                    ),
                ],
              ),
            ],
          ),
          const Divider(),
          for (final food in meal.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.circle_outlined,
                    color: AppColors.neonGreen,
                    size: 12,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: UiText(food, style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          if (meal.kcal != null || meal.proteinG != null)
            UiText(
              'Amounts are estimates.',
              style: TextStyle(fontSize: 10, color: p.secondary),
            ),
        ],
      ),
    );
  }
}

/// MealCardView, DietPlanView.swift:265-386. Medicine references are static, not a schedule.
class _MacroTile extends StatelessWidget {
  const _MacroTile({required this.item});
  final (String, String, String, Color) item;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 3),
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      color: item.$4.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      children: [
        UiText(
          item.$1,
          style: TextStyle(fontSize: 10, color: Palette.of(context).secondary),
        ),
        UiText(item.$2, style: mono(13, FontWeight.bold, item.$4)),
        UiText(item.$3, style: mono(9, FontWeight.w500, item.$4)),
      ],
    ),
  );
}

class _MealCard extends StatelessWidget {
  const _MealCard({required this.meal});
  final DietMealPlan meal;
  @override
  Widget build(BuildContext context) {
    final m = meal;
    final p = Palette.of(context);
    final color = AppColors.fromHex(m.accentColorHex);
    final title = switch (m.mealTime) {
      'Breakfast' => 'Oats bowl (source example)',
      'Lunch' => 'Quinoa & dal thali (source example)',
      'Evening Snack' => 'Green tea & roasted seeds (source example)',
      _ => 'Steamed bowl (source example)',
    };
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: color.withValues(alpha: .18),
                child: Icon(
                  m.mealTime == 'Breakfast'
                      ? Icons.local_cafe
                      : m.mealTime == 'Evening Snack'
                      ? Icons.eco
                      : m.mealTime == 'Dinner'
                      ? Icons.nightlight_round
                      : Icons.restaurant,
                  color: color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      '${m.mealTime.toUpperCase()} • ${m.optimalTime}',
                      style: mono(10, FontWeight.bold, color),
                    ),
                    UiText(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  UiText(
                    '${m.calories} kcal',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  UiText(
                    m.glycemicIndex,
                    style: const TextStyle(
                      fontSize: 9,
                      color: AppColors.neonGreen,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Divider(),
          const SectionLabel('FOODS IN SOURCE EXAMPLE (medical review)'),
          const SizedBox(height: 8),
          for (final food in m.recommendedFoods)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.circle_outlined,
                    color: AppColors.neonGreen,
                    size: 12,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: UiText(food, style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          if (m.medicinesToTakeWith.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primaryRed.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.primaryRed.withValues(alpha: .2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionLabel(
                    'SOURCE MEDICINE REFERENCES (medical review)',
                    color: AppColors.primaryRed,
                  ),
                  for (final med in m.medicinesToTakeWith)
                    UiText(med, style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
          ReviewText('Source benefit claim (unverified): ${m.clinicalBenefit}'),
          UiText(
            'These examples are not linked to your medicine schedule.',
            style: TextStyle(fontSize: 10, color: p.secondary),
          ),
        ],
      ),
    );
  }
}
