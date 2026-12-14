import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/platform/emergency_location.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/reference_widgets.dart';

const _publicListing = 'https://mybharat.gov.in/pages/health_and_fitness';

class NearbyCampsSheet extends StatefulWidget {
  const NearbyCampsSheet({super.key, this.launcher, this.locate});

  final Future<bool> Function(Uri)? launcher;
  final Future<EmergencyLocation> Function()? locate;

  @override
  State<NearbyCampsSheet> createState() => _NearbyCampsSheetState();
}

class _NearbyCampsSheetState extends State<NearbyCampsSheet> {
  final _pin = TextEditingController();
  bool _busy = false;
  bool _usedMaps = false;
  String? _error;
  String? _searchedPin;
  String? _district;
  DateTime? _checkedAt;
  List<_HealthCamp> _results = const [];

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _search({required bool useLocation}) async {
    if (_busy) return;
    final pin = _pin.text.trim();
    if (!useLocation && !RegExp(r'^[1-9][0-9]{5}$').hasMatch(pin)) {
      setState(() => _error = 'Enter a valid six-digit Indian PIN code.');
      return;
    }
    FocusScope.of(context).unfocus();
    final api = context.read<ApiClient>();
    setState(() {
      _busy = true;
      _error = null;
      _searchedPin = null;
      _district = null;
      _checkedAt = null;
      _results = const [];
    });
    try {
      final Map<String, dynamic> input;
      if (useLocation) {
        final location =
            await (widget.locate ?? EmergencyLocationService().load)();
        if (!mounted) return;
        if (!location.available ||
            location.latitude == null ||
            location.longitude == null) {
          setState(() => _error = location.description);
          return;
        }
        input = {
          'location': {
            'latitude': double.parse(location.latitude!.toStringAsFixed(3)),
            'longitude': double.parse(location.longitude!.toStringAsFixed(3)),
          },
        };
      } else {
        input = {'pin_code': pin};
      }
      final data = await api.postJson(
        '/health-camps/nearby',
        input,
        timeout: const Duration(seconds: 33),
      );
      if (!mounted) return;
      final code = data['pinCode'];
      final district = data['district'];
      final checked = DateTime.tryParse(data['checkedAt']?.toString() ?? '');
      final results = data['camps'];
      if (code is! String || checked == null || results is! List) {
        throw const FormatException();
      }
      setState(() {
        _searchedPin = code;
        _district = district is String && district.isNotEmpty ? district : null;
        _checkedAt = checked;
        _usedMaps =
            data['usedMaps'] == true || useLocation || _district != null;
        _results = results
            .whereType<Map<String, dynamic>>()
            .map(_HealthCamp.parse)
            .nonNulls
            .toList();
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error.statusCode) {
            401 => 'Sign in to search for nearby health camps.',
            422 => 'Your location did not match an Indian PIN code. Enter a PIN code to search.',
            429 => 'Please wait a minute before searching again.',
            503 when useLocation =>
              'Location lookup is unavailable. Search by PIN code.',
            _ => 'Could not check health camp notices. Try again or open MY Bharat.',
          },
        );
      }
    } on FormatException {
      if (mounted) {
        setState(
          () => _error = 'Could not check health camp notices. Try again or open MY Bharat.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Uri uri) =>
      openReferenceUri(context, uri, launcher: widget.launcher);

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final checked = _checkedAt;
    final district = _district;
    final date = DateFormat.yMMMd(uiDateLocale(context));
    return ReferenceSheet(
      title: 'Free health camps',
      icon: Icons.location_on_outlined,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const UiText('Find upcoming camps with verified free tests.'),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('camp-pin'),
                  controller: _pin,
                  maxLength: 6,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(useLocation: false),
                  decoration: plainFieldDecoration(
                    context,
                    'PIN code',
                  ).copyWith(counterText: ''),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('camp-search'),
                      onPressed: _busy
                          ? null
                          : () => _search(useLocation: false),
                      child: const UiText('Find camps'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('camp-use-location'),
                      onPressed: _busy
                          ? null
                          : () => _search(useLocation: true),
                      icon: const Icon(Icons.my_location, size: 16),
                      label: const UiText('Use my location'),
                    ),
                  ],
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      label: uiCopy(context, error),
                      excludeSemantics: true,
                      child: UiText(error),
                    ),
                  ),
              ],
            ),
          ),
          if (_searchedPin case final pin?) ...[
            const SizedBox(height: 14),
            Text(
              '${uiCopy(context, 'PIN code')} $pin',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (district != null)
              Text(
                '${uiCopy(context, 'District')} $district',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            if (checked != null)
              Text(
                '${uiCopy(context, 'Checked')} ${DateFormat.yMMMd(uiDateLocale(context)).add_jm().format(checked.toLocal())}',
                style: TextStyle(color: palette.secondary),
              ),
            if (_usedMaps) const UiText('Location from Google Maps'),
            const SizedBox(height: 8),
            if (_results.isEmpty)
              UiText(
                district == null
                    ? 'No verified upcoming camp with listed free tests was found for this PIN code.'
                    : 'No verified upcoming camp with listed free tests was found for this district.',
              ),
            for (final camp in _results)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _CampCard(camp: camp, date: date, onOpen: _open),
              ),
          ],
          TextButton.icon(
            onPressed: () => _open(Uri.parse(_publicListing)),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const UiText('Browse MY Bharat events'),
          ),
        ],
      ),
    );
  }
}

class _CampCard extends StatelessWidget {
  const _CampCard({
    required this.camp,
    required this.date,
    required this.onOpen,
  });

  final _HealthCamp camp;
  final DateFormat date;
  final ValueChanged<Uri> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = Palette.of(context);
    final time = camp.end == null || camp.start == camp.end
        ? date.format(camp.start)
        : '${date.format(camp.start)} – ${date.format(camp.end!)}';
    final registration = switch (camp.registration) {
      'walk_in' =>
        'Walk in. The organiser says advance registration is unnecessary.',
      'on_site' => 'Register at the venue.',
      'online' => 'Open the official notice and choose Apply.',
      'closed' => 'The registration deadline has passed.',
      _ => 'Check registration on the official notice.',
    };
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            camp.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          Text(time, style: TextStyle(color: palette.secondary)),
          Text(camp.venue),
          if (camp.pinCode case final pin? when !camp.venue.contains(pin))
            Text('${uiCopy(context, 'PIN code')} $pin'),
          Text(camp.organizer, style: TextStyle(color: palette.secondary)),
          const SizedBox(height: 8),
          const UiText(
            'Free tests',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          for (final test in camp.freeTests) UiText(test),
          if (camp.audience case final audience?)
            Text(audience)
          else
            const UiText('See the official notice for who can attend.'),
          const SizedBox(height: 8),
          UiText(registration),
          if (camp.registerBy case final deadline?)
            Text('${uiCopy(context, 'Register by')} ${date.format(deadline)}'),
          TextButton.icon(
            onPressed: () => onOpen(camp.source),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const UiText('Official camp notice'),
          ),
        ],
      ),
    );
  }
}

class _HealthCamp {
  const _HealthCamp({
    required this.title,
    required this.venue,
    required this.pinCode,
    required this.organizer,
    required this.start,
    required this.end,
    required this.freeTests,
    required this.audience,
    required this.registration,
    required this.registerBy,
    required this.source,
  });

  final String title;
  final String venue;
  final String? pinCode;
  final String organizer;
  final DateTime start;
  final DateTime? end;
  final List<String> freeTests;
  final String? audience;
  final String? registration;
  final DateTime? registerBy;
  final Uri source;

  static bool _isCampNotice(Uri source) {
    if (source.scheme != 'https' ||
        source.userInfo.isNotEmpty ||
        source.hasPort) {
      return false;
    }
    return switch (source.host) {
      'mybharat.gov.in' => const {
        '/pages/health_and_fitness_detail',
        '/vo/pages/event_detail',
      }.contains(source.path),
      'www.novarace.in' =>
        RegExp(r'^/events/lions-[a-z0-9-]{1,90}/$').hasMatch(source.path) &&
            !source.hasQuery &&
            !source.hasFragment,
      _ => false,
    };
  }

  static _HealthCamp? parse(Map<String, dynamic> row) {
    String? text(String key) => row[key] is String ? row[key] as String : null;
    final title = text('title');
    final venue = text('venue');
    final organizer = text('organizer');
    final start = DateTime.tryParse(text('startsOn') ?? '');
    final source = Uri.tryParse(text('sourceUrl') ?? '');
    final tests = row['freeTests'];
    if (title == null ||
        venue == null ||
        organizer == null ||
        start == null ||
        source == null ||
        !_isCampNotice(source) ||
        tests is! List ||
        tests.whereType<String>().isEmpty) {
      return null;
    }
    return _HealthCamp(
      title: title,
      venue: venue,
      pinCode: text('pinCode'),
      organizer: organizer,
      start: start,
      end: DateTime.tryParse(text('endsOn') ?? ''),
      freeTests: tests.whereType<String>().toList(),
      audience: text('audience'),
      registration: text('registration'),
      registerBy: DateTime.tryParse(text('registerBy') ?? ''),
      source: source,
    );
  }
}
