import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/i18n/ui_text.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/welfare.dart';
import '../../store/app_store.dart';
import 'family_schemes_sheet.dart';
import 'nearby_camps_sheet.dart';

Future<void> showGovtSchemes(BuildContext context) =>
    showIosSheet(context, (_) => const GovtSchemesSheet());

class GovtSchemesSheet extends StatefulWidget {
  const GovtSchemesSheet({super.key, this.launcher});
  final Future<bool> Function(Uri)? launcher;

  @override
  State<GovtSchemesSheet> createState() => _GovtSchemesSheetState();
}

class _GovtSchemesSheetState extends State<GovtSchemesSheet> {
  String search = '';
  String category = 'All';
  static const categories = [
    'All',
    'Insurance',
    'Elderly',
    'Generic Meds',
    'Maternal/Child',
    'Digital Health',
  ];

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final schemes = context.read<AppStore>().govtSchemes.where((scheme) {
      final query = search.trim().toLowerCase().replaceAll('-', ' ');
      final terms = [
        scheme.name,
        scheme.acronym,
        scheme.summary,
        scheme.searchTerms,
        uiCopy(context, scheme.name),
        uiCopy(context, scheme.summary),
      ].join(' ').toLowerCase().replaceAll('-', ' ');
      return (category == 'All' || category == scheme.category) &&
          terms.contains(query);
    }).toList();
    return ReferenceSheet(
      title: 'Govt Schemes',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('family-schemes'),
                onPressed: () => showIosSheet(
                  context,
                  (_) => FamilySchemesSheet(launcher: widget.launcher),
                ),
                icon: const Icon(Icons.person_outline),
                label: const UiText('Schemes for you'),
              ),
              OutlinedButton.icon(
                key: const Key('nearby-health-camps'),
                onPressed: () => showIosSheet(
                  context,
                  (_) => NearbyCampsSheet(launcher: widget.launcher),
                ),
                icon: const Icon(Icons.location_on_outlined),
                label: const UiText('Free health camps'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: TextField(
              key: const Key('scheme-search'),
              onChanged: (text) => setState(() => search = text),
              decoration: plainFieldDecoration(
                context,
                'Search Ayushman, Jan Aushadhi, ABHA...',
              ).copyWith(prefixIcon: const Icon(Icons.search)),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final item in categories)
                FilterChip(
                  key: Key('scheme-category-$item'),
                  label: UiText(item),
                  selected: item == category,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => category = item),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (schemes.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: UiText('No schemes match this search.'),
            ),
          for (final scheme in schemes)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassPanel(
                padding: EdgeInsets.zero,
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    key: Key(
                      scheme.acronym == 'AB-PMJAY'
                          ? 'scheme-hero'
                          : 'scheme-${scheme.acronym}',
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: AppColors.fromHex(scheme.badgeColorHex)
                          .withValues(alpha: .13),
                      foregroundColor: AppColors.fromHex(scheme.badgeColorHex),
                      child: Icon(_schemeIcon(scheme.category)),
                    ),
                    title: UiText(
                      scheme.name,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        UiText(
                          scheme.coverageAmount,
                          style: TextStyle(
                            color: p.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        UiText(
                          scheme.summary,
                          style: TextStyle(color: p.secondary),
                        ),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showIosSheet(
                      context,
                      (_) => SchemeDetailSheet(
                        scheme: scheme,
                        launcher: widget.launcher,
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

IconData _schemeIcon(String category) => switch (category) {
  'Insurance' => Icons.shield_outlined,
  'Generic Meds' => Icons.medication_outlined,
  'Digital Health' => Icons.badge_outlined,
  'Maternal/Child' => Icons.favorite_outline,
  _ => Icons.person_outline,
};

class SchemeDetailSheet extends StatelessWidget {
  const SchemeDetailSheet({super.key, required this.scheme, this.launcher});
  final GovtHealthScheme scheme;
  final Future<bool> Function(Uri)? launcher;

  @override
  Widget build(BuildContext context) {
    final s = scheme;
    final palette = Palette.of(context);
    final accent = AppColors.fromHex(s.badgeColorHex);
    void open(String url) =>
        openReferenceUri(context, Uri.parse(url), launcher: launcher);

    return ReferenceSheet(
      title: s.acronym,
      accent: accent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(s.ministry, style: TextStyle(color: palette.secondary)),
                const SizedBox(height: 4),
                UiText(
                  s.name,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                UiText(
                  s.coverageAmount,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                UiText(
                  s.eligibility,
                  style: TextStyle(color: palette.secondary),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PillButton(
                      key: const Key('scheme-eligibility-portal'),
                      label: s.portalLabel,
                      icon: Icons.open_in_new,
                      foreground: AppColors.onAccent,
                      background: accent,
                      onTap: () => open(s.portal),
                    ),
                    if (s.hospitals case final url?)
                      PillButton(
                        key: const Key('scheme-find-hospitals'),
                        label: 'Find empanelled hospitals',
                        foreground: palette.text,
                        background: palette.field,
                        onTap: () => open(url),
                      ),
                    if (s.helpline case final number?)
                      PillButton(
                        key: const Key('scheme-call-helpline'),
                        label: 'PM-JAY helpline',
                        icon: Icons.phone_outlined,
                        foreground: palette.text,
                        background: palette.field,
                        onTap: () => openReferenceUri(
                          context,
                          Uri(scheme: 'tel', path: number),
                          launcher: launcher,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const UiText(
                  'What it covers',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                for (final benefit in s.benefits)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: UiText(
                      benefit,
                      style: TextStyle(color: palette.secondary),
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => open(s.source),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const UiText('Official source'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
