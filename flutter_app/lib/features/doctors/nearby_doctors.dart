import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/platform/emergency_location.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sheet_scaffold.dart';
import 'doctor_directory_api.dart';
import 'doctor_profile_sheet.dart';

class NearbyDoctors extends StatefulWidget {
  const NearbyDoctors({
    super.key,
    this.locate,
    this.onBookingSaved,
    this.initialSearch,
  });

  final VoidCallback? onBookingSaved;

  final Future<EmergencyLocation> Function()? locate;
  final DoctorSearchRequest? initialSearch;

  @override
  State<NearbyDoctors> createState() => _NearbyDoctorsState();
}

class _NearbyDoctorsState extends State<NearbyDoctors> {
  final _area = TextEditingController();
  final _name = TextEditingController();
  String _specialty = 'All';
  EmergencyLocation? _location;
  String? _error;
  RegistryMatch? _registry;
  bool _busy = false;
  DoctorSearchResult? _results;

  @override
  void initState() {
    super.initState();
    if (widget.initialSearch case final query?) {
      _area.text = query.area;
      _name.text = query.name;
      _specialty = query.specialty;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(useLocation: query.area.isEmpty);
      });
    }
  }

  @override
  void dispose() {
    _area.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _search({bool useLocation = false}) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final api = DoctorDirectoryApi(context.read<ApiClient>());
    final language = Localizations.localeOf(context).languageCode;
    final name = _name.text.trim();
    final specialty = _specialty;
    final area = useLocation ? '' : _area.text.trim();
    if (!useLocation && area.isEmpty && _location == null) {
      setState(() => _error = 'Use your location or enter a town or PIN code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _results = null;
    });
    try {
      if (useLocation) {
        final location =
            await (widget.locate ?? EmergencyLocationService().load)();
        if (!mounted) return;
        if (!location.available) {
          setState(() {
            _location = null;
            _error =
                '${location.description}. Enter a town or PIN code to search.';
          });
          return;
        }
        _area.clear();
        _location = location;
      }
      final location = area.isEmpty ? _location : null;
      double? approximate(double? value) =>
          value == null ? null : double.parse(value.toStringAsFixed(2));
      final doctors = await api.search(
        latitude: approximate(location?.latitude),
        longitude: approximate(location?.longitude),
        area: area,
        name: name,
        specialty: specialty,
        language: language,
      );
      if (mounted) setState(() => _results = doctors);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object {
      if (mounted) {
        setState(() => _error = 'Doctor search is temporarily unavailable.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Uri _mapsSearch() {
    final location = _location;
    final area = _area.text.trim();
    final type = _specialty == 'All' ? 'doctors' : '$_specialty doctors';
    final query = [
      if (_name.text.trim().isNotEmpty) _name.text.trim(),
      type,
      if (area.isNotEmpty)
        'near $area'
      else if (location != null)
        'near ${location.latitude!.toStringAsFixed(2)},${location.longitude!.toStringAsFixed(2)}',
    ].join(' ');
    return Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final api = DoctorDirectoryApi(context.read<ApiClient>());
    final terms = api.origin?.resolve('/doctors/about');
    final results = _results;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiText(
                'Search near you',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 4),
              UiText(
                'Use your approximate location or enter an area.',
                style: TextStyle(color: p.secondary),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('doctors-area'),
                controller: _area,
                enabled: !_busy,
                maxLength: 120,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: uiCopy(context, 'Town or PIN code'),
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  counterText: '',
                  isDense: true,
                ),
              ),
              TextField(
                key: const Key('doctors-search'),
                controller: _name,
                enabled: !_busy,
                maxLength: 120,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: uiCopy(context, 'Doctor or clinic name'),
                  prefixIcon: const Icon(Icons.search),
                  counterText: '',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final specialty in doctorSearchSpecialties)
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ChoiceChip(
                          key: Key('specialty-$specialty'),
                          label: UiText(specialty),
                          selected: specialty == _specialty,
                          onSelected: _busy
                              ? null
                              : (_) => setState(() => _specialty = specialty),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    key: const Key('doctors-use-location'),
                    onPressed: _busy ? null : () => _search(useLocation: true),
                    icon: const Icon(Icons.my_location, size: 17),
                    label: const UiText('Use my location'),
                  ),
                  OutlinedButton(
                    key: const Key('doctors-submit'),
                    onPressed: _busy ? null : _search,
                    child: const UiText('Search'),
                  ),
                ],
              ),
              if (terms != null)
                TextButton(
                  onPressed: () => openDoctorLink(context, terms),
                  child: const UiText('Terms and privacy'),
                ),
            ],
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: UiText('Finding nearby doctors…'),
          ),
        ],
        if (_error case final message?)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: UiText(
              message,
              key: const Key('doctors-error'),
              style: TextStyle(color: p.text),
            ),
          ),
        if (results?.sourceDate case final date?)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: UiText(
              'OpenStreetMap listings from $date',
              style: TextStyle(color: p.secondary),
            ),
          ),
        if (results?.expanded == true)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: UiText('Showing the closest mapped doctors within 50 km.'),
          ),
        if (results != null && results.doctors.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: UiText(
              'No matching doctors were found. Try another specialty or area.',
            ),
          ),
        if (results != null)
          for (final doctor in results.doctors)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _NearbyDoctorCard(
                doctor: doctor,
                onTap: () => showIosSheet<void>(
                  context,
                  (_) => DoctorProfileSheet(
                    listing: doctor,
                    onSaved: widget.onBookingSaved,
                  ),
                ),
              ),
            ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextButton.icon(
            key: const Key('doctors-open-maps'),
            onPressed: _busy
                ? null
                : () => openDoctorLink(context, _mapsSearch()),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const UiText('Search in Google Maps'),
          ),
        ),
        TextButton.icon(
          key: const Key('verify-known-doctor'),
          onPressed: () async {
            final match = await checkDoctorRegistration(context);
            if (mounted && match != null) setState(() => _registry = match);
          },
          icon: const Icon(Icons.badge_outlined, size: 16),
          label: const UiText('Check a doctor’s registration'),
        ),
        if (_registry case final verified?)
          Padding(
            padding: const EdgeInsets.all(12),
            child: DoctorRegistrationResult(result: verified),
          ),
      ],
    );
  }
}

class _NearbyDoctorCard extends StatelessWidget {
  const _NearbyDoctorCard({required this.doctor, required this.onTap});

  final DoctorListing doctor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Material(
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.line),
      ),
      child: InkWell(
        key: Key('nearby-doctor-${doctor.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.medical_services_outlined, color: p.accent, size: 23),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doctor.name,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (doctor.address.isNotEmpty)
                      Text(
                        doctor.address,
                        style: TextStyle(color: p.secondary, fontSize: 13),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      runSpacing: 4,
                      spacing: 8,
                      children: [
                        if (doctor.distance case final distance?)
                          Text(
                            '$distance km',
                            style: TextStyle(color: p.secondary),
                          ),
                        if (doctor.rating case final rating?)
                          Text(
                            '★ $rating (${doctor.ratingCount ?? 0})',
                            style: TextStyle(color: p.text),
                          ),
                        DoctorDirectoryCredit(listing: doctor),
                      ],
                    ),
                    if (doctor.publishedRegistration)
                      const UiText('Published registration available'),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
