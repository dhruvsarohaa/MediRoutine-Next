import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/i18n/ui_text.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/welfare.dart';
import '../../store/app_store.dart';
import '../savings/family_medicine_picker.dart';
import 'schemes_sheet.dart';

const _mySchemeFinder = 'https://search.myscheme.gov.in/search/user-journey';

const _childScreening = (
  'Rashtriya Bal Swasthya Karyakram 2.0',
  'https://www.pib.gov.in/PressReleasePage.aspx?PRID=2257617&lang=2&reg=48',
);
const _keralaChildHealth = (
  'Arogya Kiranam',
  'https://gmctcr.kerala.gov.in/content?cid=32',
);
const _gujaratMaternity = (
  'Mukhyamantri Matrushakti Yojana',
  'https://wcd.gujarat.gov.in/initiativedetails?id=292',
);
const _nationalMaternity = [
  (
    'Janani Shishu Suraksha Karyakram',
    'https://nhm.gov.in/index4.php?lang=1&level=0&lid=171&linkid=150',
  ),
  ('Pradhan Mantri Surakshit Matritva Abhiyan', 'https://pmsma.mohfw.gov.in/'),
  (
    'Pradhan Mantri Matru Vandana Yojana',
    'https://spniwcd.wcd.gov.in/pradhan-mantri-matru-vandana-yojna/faqs',
  ),
];

const _statePortals = {
  'Delhi': (
    'Delhi Arogya Kosh',
    'https://health.delhi.gov.in/health/delhi-arogya-kosh',
  ),
  'Haryana': (
    'Chirayu Haryana',
    'https://ayushmanbharat.haryana.gov.in/policy-guidelines/',
  ),
  'Karnataka': (
    'Ayushman Bharat Arogya Karnataka',
    'https://bengaluruurban.nic.in/en/healthdept/ayushman-bharth-arogya-karnataka/',
  ),
  'Kerala': (
    'Karunya Arogya Suraksha Padhathi',
    'https://sha.kerala.gov.in/?page_id=110',
  ),
  'Madhya Pradesh': (
    'Ayushman Bharat Niramayam',
    'https://ayushmanbharat.mp.gov.in/',
  ),
  'Maharashtra': (
    'Mahatma Jyotirao Phule Jan Arogya Yojana',
    'https://nhm.maharashtra.gov.in/en/publication/mahatma-jyotirao-phule-jan-arogya-yojana/',
  ),
  'Odisha': ('Gopabandhu Jana Arogya Yojana', 'https://gjay.odisha.gov.in/'),
  'Rajasthan': (
    'Mukhyamantri Ayushman Arogya Yojana',
    'https://maayojana.rajasthan.gov.in/',
  ),
  'Tamil Nadu': (
    'Chief Minister’s Comprehensive Health Insurance Scheme',
    'https://www.cmchistn.com/enrollment/',
  ),
  'Telangana': (
    'Rajiv Aarogyasri Scheme',
    'https://rajivaarogyasri.telangana.gov.in/ASRI2.0/portal/aarogyasri-scheme.html',
  ),
  'Uttar Pradesh': (
    'Mukhyamantri Jan Arogya Abhiyan',
    'https://sachis.in/about-mmjaa',
  ),
  'West Bengal': (
    'Swasthya Sathi',
    'https://coochbehar.gov.in/swasthya-sathi/',
  ),
};

const _states = [
  'Andaman and Nicobar Islands',
  'Andhra Pradesh',
  'Arunachal Pradesh',
  'Assam',
  'Bihar',
  'Chandigarh',
  'Chhattisgarh',
  'Dadra and Nagar Haveli and Daman and Diu',
  'Delhi',
  'Goa',
  'Gujarat',
  'Haryana',
  'Himachal Pradesh',
  'Jammu and Kashmir',
  'Jharkhand',
  'Karnataka',
  'Kerala',
  'Ladakh',
  'Lakshadweep',
  'Madhya Pradesh',
  'Maharashtra',
  'Manipur',
  'Meghalaya',
  'Mizoram',
  'Nagaland',
  'Odisha',
  'Puducherry',
  'Punjab',
  'Rajasthan',
  'Sikkim',
  'Tamil Nadu',
  'Telangana',
  'Tripura',
  'Uttar Pradesh',
  'Uttarakhand',
  'West Bengal',
];

class FamilySchemesSheet extends StatefulWidget {
  const FamilySchemesSheet({super.key, this.launcher});

  final Future<bool> Function(Uri)? launcher;

  @override
  State<FamilySchemesSheet> createState() => _FamilySchemesSheetState();
}

class _FamilySchemesSheetState extends State<FamilySchemesSheet> {
  late String? _memberId = context.read<AppStore>().thisPhoneProfile?.id;
  final _maternityMembers = <String>{};
  final _esiMembers = <String>{};

  void _open(String url) =>
      openReferenceUri(context, Uri.parse(url), launcher: widget.launcher);

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final palette = Palette.of(context);
    final member = store.familyMembers
        .where((item) => item.id == _memberId)
        .firstOrNull;
    final memberId = member?.id;
    final age = member?.age ?? 0;
    final savedRegion = memberId == null
        ? null
        : store.schemeRegionFor(memberId);
    final region = _states.contains(savedRegion) ? savedRegion : null;
    final showMaternity = _maternityMembers.contains(memberId);
    final officialLinks = [
      if (age >= 1 && age <= 18)
        (_childScreening, 'Check official eligibility'),
      if (_statePortals[region] case final stateScheme?)
        (stateScheme, 'Check state eligibility'),
      if (region == 'Kerala' && age >= 1 && age < 18)
        (_keralaChildHealth, 'Check state eligibility'),
      if (showMaternity) ...[
        if (region == 'Gujarat') (_gujaratMaternity, 'Check state eligibility'),
        for (final scheme in _nationalMaternity)
          (scheme, 'Check official eligibility'),
      ],
    ];
    final likely = memberId == null
        ? const <GovtHealthScheme>[]
        : [
            for (final scheme in store.govtSchemes)
              if (switch (scheme.acronym) {
                'Vay Vandana' => age >= 70,
                'ESI' => _esiMembers.contains(memberId),
                'JSY' => showMaternity,
                _ => false,
              })
                scheme,
          ];
    final other = store.govtSchemes
        .where((scheme) => scheme.acronym == 'AB-PMJAY')
        .firstOrNull;

    return ReferenceSheet(
      title: 'Schemes for you',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          GlassPanel(
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FamilyMedicinePicker(
                    store: store,
                    memberId: memberId,
                    keyPrefix: 'scheme-family-member',
                    onSelect: (id) => setState(() => _memberId = id),
                  ),
                  if (memberId != null) ...[
                    if (age > 0)
                      Text(
                        '${uiCopy(context, 'Age')} $age',
                        style: TextStyle(color: palette.secondary),
                      ),
                    DropdownButton<String>(
                      key: const Key('scheme-state'),
                      isExpanded: true,
                      value: region,
                      hint: const UiText('State or union territory'),
                      items: [
                        if (region != null)
                          const DropdownMenuItem(
                            value: '',
                            child: UiText('None'),
                          ),
                        for (final state in _states)
                          DropdownMenuItem(
                            key: Key('scheme-state-$state'),
                            value: state,
                            child: UiText(state),
                          ),
                      ],
                      onChanged: (state) => store.saveSchemeRegion(
                        memberId,
                        state == '' ? null : state,
                      ),
                    ),
                    CheckboxListTile(
                      key: const Key('scheme-maternity'),
                      contentPadding: EdgeInsets.zero,
                      title: const UiText('Show maternity schemes'),
                      value: showMaternity,
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          _maternityMembers.add(memberId);
                        } else {
                          _maternityMembers.remove(memberId);
                        }
                      }),
                    ),
                    CheckboxListTile(
                      key: const Key('scheme-esi'),
                      contentPadding: EdgeInsets.zero,
                      title: const UiText('ESI member or dependant'),
                      value: _esiMembers.contains(memberId),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          _esiMembers.add(memberId);
                        } else {
                          _esiMembers.remove(memberId);
                        }
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (likely.isNotEmpty || officialLinks.isNotEmpty) ...[
            const UiText(
              'Possible matches',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            for (final scheme in likely) _schemeCard(context, scheme),
            for (final ((name, url), label) in officialLinks)
              ListTile(
                title: UiText(name),
                subtitle: UiText(label),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(url),
              ),
            const SizedBox(height: 8),
          ],
          if (other != null) _schemeCard(context, other),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const UiText(
                  'Current schemes and eligibility',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const UiText(
                  'Enter this family member’s details on myScheme for the latest matches. Your profile details stay in MediRoutine.',
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const Key('current-myscheme-search'),
                  onPressed: () => _open(_mySchemeFinder),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const UiText('Find schemes on myScheme'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _schemeCard(BuildContext context, GovtHealthScheme scheme) => ListTile(
    key: Key('family-scheme-${scheme.acronym}'),
    title: UiText(scheme.name),
    subtitle: const UiText('Check official eligibility'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => showIosSheet(
      context,
      (_) => SchemeDetailSheet(scheme: scheme, launcher: widget.launcher),
    ),
  );
}
