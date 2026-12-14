import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sheet_scaffold.dart';
import 'clinic_booking_sheet.dart';
import 'doctor_directory_api.dart';

final _register = Uri.https(
  'nmc.org.in',
  '/information-desk/indian-medical-register',
);

Future<RegistryMatch?> checkDoctorRegistration(
  BuildContext context, {
  String? name,
}) => showDialog<RegistryMatch>(
  context: context,
  builder: (_) => _RegistrationDialog(
    name: name,
    api: DoctorDirectoryApi(context.read<ApiClient>()),
  ),
);

class DoctorRegistrationResult extends StatelessWidget {
  const DoctorRegistrationResult({super.key, this.result});
  final RegistryMatch? result;

  @override
  Widget build(BuildContext context) {
    final match = result;
    if (match?.status != 'matched') {
      return UiText(switch (match?.status) {
        'no_match' =>
          'No exact registry match for that name, number and council.',
        'review_register' => 'Check this entry with the medical council.',
        'unavailable' => 'The registry could not be reached. Try again.',
        _ => 'Registration has yet to be checked.',
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const UiText(
          'Registration matched in the Indian Medical Register',
          key: Key('doctor-registry-match'),
        ),
        Text(
          [
            match?.name,
            match?.number,
            match?.council,
            match?.qualification,
          ].nonNulls.where((value) => value.isNotEmpty).join('\n'),
        ),
      ],
    );
  }
}

Future<void> openDoctorLink(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // An external browser may be unavailable on a managed device.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: UiText('Could not open the link.')));
  }
}

class DoctorDirectoryCredit extends StatelessWidget {
  const DoctorDirectoryCredit({super.key, required this.listing});

  final DoctorListing listing;

  @override
  Widget build(BuildContext context) => Text(
    listing.isOpenStreetMap ? '© OpenStreetMap contributors' : 'Google Maps',
    style: TextStyle(
      fontFamily: 'Roboto',
      fontSize: 12,
      color: Palette.of(context).isDark
          ? Colors.white
          : const Color(0xFF5E5E5E),
    ),
  );
}

class DoctorProfileSheet extends StatefulWidget {
  const DoctorProfileSheet({
    super.key,
    required this.listing,
    this.onSaved,
    this.initialProfile,
  });

  final DoctorListing listing;
  final VoidCallback? onSaved;
  final DoctorProfile? initialProfile;

  @override
  State<DoctorProfileSheet> createState() => _DoctorProfileSheetState();
}

class _DoctorProfileSheetState extends State<DoctorProfileSheet> {
  late Future<DoctorProfile> _loading;
  bool _started = false;
  RegistryMatch? _checkedRegistration;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      final initial = widget.initialProfile;
      _loading = initial == null ? _load() : Future.value(initial);
    }
  }

  Future<DoctorProfile> _load() async => DoctorDirectoryApi(
    context.read<ApiClient>(),
  ).profile(widget.listing.id, Localizations.localeOf(context).languageCode);

  Future<void> _verify() async {
    final result = await checkDoctorRegistration(
      context,
      name: widget.listing.name,
    );
    if (mounted && result != null) {
      setState(() => _checkedRegistration = result);
    }
  }

  Future<void> _book(DoctorProfile profile) async {
    final saved = await showIosSheet<bool>(
      context,
      (_) => ClinicBookingSheet(profile: profile),
    );
    if (saved != true || !mounted) return;
    Navigator.of(context).pop();
    widget.onSaved?.call();
  }

  Widget _section(String label, List<Widget> children) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiText(
              label,
              style: TextStyle(
                color: p.text,
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 7),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _link(String label, Uri? uri, {bool localize = true}) => TextButton(
    onPressed: uri == null ? null : () => openDoctorLink(context, uri),
    style: TextButton.styleFrom(alignment: AlignmentDirectional.centerStart),
    child: localize ? UiText(label) : Text(label),
  );

  Widget _fee(String label, Map<String, dynamic>? fee) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UiText(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (fee == null) const UiText('Ask the clinic for the current fee.'),
        if (fee != null) ...[
          Text('${fee['amount']}'),
          _link(
            '${fee['source']}',
            publicDoctorUrl(fee['url']),
            localize: false,
          ),
          if (fee['checkedOn'] case final String date when date.isNotEmpty)
            UiText(
              'Source checked $date. Confirm the current fee with the clinic.',
            ),
        ],
      ],
    ),
  );

  Widget _registration(
    RegistryMatch? result, [
    Map<String, dynamic>? published,
  ]) => _section('Medical registration', [
    DoctorRegistrationResult(result: result),
    if (published != null) ...[
      const SizedBox(height: 8),
      const UiText('Published qualifications'),
      Text('${published['qualification']}'),
      _link(
        '${published['source']}',
        publicDoctorUrl(published['url']),
        localize: false,
      ),
    ],
    TextButton(
      key: const Key('doctor-verify-registration'),
      style: TextButton.styleFrom(alignment: AlignmentDirectional.centerStart),
      onPressed: _verify,
      child: const UiText('Check registration number'),
    ),
    _link('Open Indian Medical Register', _register),
  ]);

  Widget _review(Map<String, dynamic> review, Uri? mapsUrl) {
    final photo = publicDoctorUrl(review['authorPhoto']);
    final author = publicDoctorUrl(review['authorUrl']);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (photo != null) ...[
                ClipOval(
                  child: Image.network(
                    photo.toString(),
                    width: 32,
                    height: 32,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.account_circle_outlined, size: 32),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: author != null
                    ? _link('${review['author']}', author, localize: false)
                    : Text(
                        '${review['author']}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ],
          ),
          Text(
            [
              if (review['rating'] != null) '★ ${review['rating']}',
              if (review['date'] case final String date when date.isNotEmpty)
                date,
            ].join(' · '),
          ),
          if (review['text'] case final String text when text.isNotEmpty)
            Text(text),
          _link(
            'Read review on Google Maps',
            publicDoctorUrl(review['url']) ?? mapsUrl,
          ),
          const Divider(),
        ],
      ),
    );
  }

  List<Widget> _details(DoctorProfile profile) {
    final listing = profile.listing;
    final directoryQuery = '"${listing.name}" ${listing.address} reviews';
    return [
      FilledButton.icon(
        key: const Key('doctor-book-by-phone'),
        onPressed: () => _book(profile),
        icon: Icon(
          profile.appointmentContacts.isEmpty
              ? Icons.edit_calendar
              : Icons.phone_outlined,
          size: 18,
        ),
        label: UiText(
          profile.appointmentContacts.isEmpty
              ? 'Record an appointment'
              : 'Book by phone',
        ),
        style: FilledButton.styleFrom(backgroundColor: AppColors.primaryRed),
      ),
      _section('Clinic details', [
        if (listing.address.isNotEmpty) SelectableText(listing.address),
        const SizedBox(height: 8),
        const UiText('Clinic phone'),
        if (profile.phone.isEmpty)
          const UiText('Phone number unavailable')
        else ...[
          SelectableText(profile.phone),
          TextButton(
            key: const Key('doctor-copy-phone'),
            style: TextButton.styleFrom(
              alignment: AlignmentDirectional.centerStart,
            ),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: profile.phone));
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: UiText('Phone number copied')),
                );
              }
            },
            child: const UiText('Copy phone number'),
          ),
        ],
        if (profile.website != null) _link('Clinic website', profile.website),
        _link(
          listing.isOpenStreetMap ? 'Open map listing' : 'Open in Google Maps',
          listing.mapsUrl,
        ),
        DoctorDirectoryCredit(listing: listing),
        if (listing.isOpenStreetMap)
          _link(
            'OpenStreetMap copyright and licence',
            Uri.https('www.openstreetmap.org', '/copyright'),
          ),
        for (final credit in profile.attributions)
          _link(
            '${credit['name']}',
            publicDoctorUrl(credit['url']),
            localize: false,
          ),
      ]),
      if (profile.appointmentContacts.any((contact) => contact.id != 'listing'))
        _section('Other clinic locations', [
          for (final contact in profile.appointmentContacts.where(
            (contact) => contact.id != 'listing',
          )) ...[
            Text(
              contact.clinicName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (contact.address.isNotEmpty) Text(contact.address),
            SelectableText(contact.phone),
            _link(contact.source, contact.url, localize: false),
          ],
        ]),
      _registration(
        _checkedRegistration ?? profile.registration,
        profile.publishedQualification,
      ),
      _section('Published fees', [
        _fee('Registration fee', profile.registrationFee),
        _fee('Consultation fee', profile.consultationFee),
      ]),
      if (!listing.isOpenStreetMap)
        _section('Reviews', [
          DoctorDirectoryCredit(listing: listing),
          if (listing.rating case final rating?)
            Text('★ $rating (${listing.ratingCount ?? 0})'),
          if (profile.reviews.isEmpty)
            const UiText('No Google Maps review text is available.'),
          for (final review in profile.reviews)
            _review(review, listing.mapsUrl),
          _link(
            'Google Maps review policies',
            Uri.https(
              'support.google.com',
              '/contributionpolicy/answer/7400114',
            ),
          ),
        ]),
      _section('Other review sources', [
        for (final source in profile.otherReviews)
          _link(
            [
              source['source'],
              if (source['rating'] case final num rating) '★ $rating',
              if (source['metric'] case final String metric
                  when metric.isNotEmpty)
                metric,
              if (source['count'] case final int count) '($count)',
            ].join(' · '),
            publicDoctorUrl(source['url']),
            localize: false,
          ),
        if (listing.isOpenStreetMap)
          _link(
            'Look up Google Maps reviews',
            Uri.https('www.google.com', '/maps/search/', {
              'api': '1',
              'query': '${listing.name} ${listing.address}',
            }),
          ),
        _link(
          'Look up reviews on Practo',
          Uri.https('www.google.com', '/search', {
            'q': 'site:practo.com $directoryQuery',
          }),
        ),
        _link(
          'Look up reviews on Justdial',
          Uri.https('www.google.com', '/search', {
            'q': 'site:justdial.com $directoryQuery',
          }),
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) => IosSheetScaffold(
    title: 'Doctor details',
    trailing: SheetPillButton(
      label: 'Close',
      bold: true,
      onTap: () => Navigator.of(context).pop(),
    ),
    child: FutureBuilder<DoctorProfile>(
      future: _loading,
      builder: (context, snapshot) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.listing.name,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (snapshot.connectionState != ConnectionState.done)
            const LinearProgressIndicator()
          else if (snapshot.hasData)
            ..._details(snapshot.data!)
          else ...[
            const UiText('Could not load details from the directory.'),
            TextButton(
              onPressed: () => setState(() => _loading = _load()),
              child: const UiText('Try again'),
            ),
            _link(
              widget.listing.isOpenStreetMap
                  ? 'Open map listing'
                  : 'Open in Google Maps',
              widget.listing.mapsUrl,
            ),
            _registration(_checkedRegistration),
          ],
        ],
      ),
    ),
  );
}

class _RegistrationDialog extends StatefulWidget {
  const _RegistrationDialog({required this.name, required this.api});
  final String? name;
  final DoctorDirectoryApi api;

  @override
  State<_RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<_RegistrationDialog> {
  final _name = TextEditingController();
  final _number = TextEditingController();
  final _council = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    _council.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final name = widget.name ?? _name.text.trim();
    final number = _number.text.trim();
    final council = _council.text.trim();
    if (name.length < 3 || number.isEmpty || council.length < 3) {
      setState(
        () => _error =
            'Enter the doctor name, registration number and medical council.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.verify(name, number, council);
      if (mounted) Navigator.of(context).pop(result);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'The registry could not be reached. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const UiText('Check doctor registration'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.name case final name?)
            Text(name)
          else
            TextField(
              key: const Key('doctor-reg-name'),
              controller: _name,
              maxLength: 120,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: uiCopy(context, 'Doctor name'),
                counterText: '',
              ),
            ),
          TextField(
            key: const Key('doctor-reg-number'),
            controller: _number,
            maxLength: 120,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: uiCopy(context, 'Registration number'),
              counterText: '',
            ),
          ),
          TextField(
            key: const Key('doctor-reg-council'),
            controller: _council,
            maxLength: 120,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: uiCopy(context, 'Medical council'),
              counterText: '',
            ),
          ),
          if (_error case final error?) UiText(error),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const UiText('Cancel'),
      ),
      TextButton(
        key: const Key('doctor-reg-submit'),
        onPressed: _busy ? null : _verify,
        child: const UiText('Verify'),
      ),
    ],
  );
}
