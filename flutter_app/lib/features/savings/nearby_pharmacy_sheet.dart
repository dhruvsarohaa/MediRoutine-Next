import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/platform/emergency_location.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/reference_widgets.dart';

class NearbyPharmacySheet extends StatefulWidget {
  const NearbyPharmacySheet({
    super.key,
    this.locate,
    this.launcher,
    this.stockItems = const [],
    this.selectionIsCurrent,
    this.selectionChanges,
  });

  final Future<EmergencyLocation> Function()? locate;
  final Future<bool> Function(Uri)? launcher;
  final List<({String label, String form})> stockItems;
  final bool Function()? selectionIsCurrent;
  final Listenable? selectionChanges;

  @override
  State<NearbyPharmacySheet> createState() => _NearbyPharmacySheetState();
}

class _NearbyPharmacySheetState extends State<NearbyPharmacySheet> {
  bool _busy = false;
  String? _error;
  bool _hasKendras = false;
  String? _mapSnapshot;
  List<_Pharmacy>? _results;
  String? _checkingPlace, _checkedPlace;
  List<List<_Pack>>? _packs;

  bool get _validSelection => widget.selectionIsCurrent?.call() ?? true;

  Future<void> _search() async {
    if (_busy || _checkingPlace != null) return;
    final api = context.read<ApiClient>();
    setState(() {
      _busy = true;
      _results = null;
      _error = null;
      _checkedPlace = null;
      _packs = null;
    });
    try {
      final location =
          await (widget.locate ?? EmergencyLocationService().load)();
      if (!mounted) return;
      if (!location.available ||
          location.latitude == null ||
          location.longitude == null) {
        setState(() => _error = location.description);
        return;
      }
      final data = await api.postJson(
        '/pharmacies/nearby?include_mapped_kendras=true',
        {
          'latitude': double.parse(location.latitude!.toStringAsFixed(4)),
          'longitude': double.parse(location.longitude!.toStringAsFixed(4)),
        },
        timeout: const Duration(seconds: 30),
      );
      if (!mounted) return;
      final raw = data['listings'];
      if (raw is! List) {
        setState(() => _error = 'Could not load nearby pharmacies.');
        return;
      }
      setState(() {
        _hasKendras = data['kind'] == 'kendra';
        _mapSnapshot = data['source'] == 'openstreetmap'
            ? data['sourceDate'] as String
            : null;
        _results = raw
            .whereType<Map<String, dynamic>>()
            .map(_Pharmacy.fromJson)
            .toList();
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.statusCode == 401
              ? 'Sign in to search nearby pharmacies.'
              : 'Could not load nearby pharmacies.',
        );
      }
    } on Exception {
      if (mounted) setState(() => _error = 'Could not load nearby pharmacies.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkStock(_Pharmacy pharmacy) async {
    if (_checkingPlace != null || !_validSelection) return;
    setState(() {
      _checkingPlace = pharmacy.placeId;
      _checkedPlace = null;
      _packs = null;
    });
    try {
      final data = await context.read<ApiClient>().postJson(
        '/pharmacies/stock',
        {
          'placeId': pharmacy.placeId,
          'items': [
            for (final item in widget.stockItems)
              {'label': item.label, 'form': item.form},
          ],
        },
        timeout: const Duration(seconds: 25),
      );
      if (!mounted || !_validSelection) return;
      if (data['source'] != 'eVitalRx' ||
          data['environment'] != pharmacy.stockCheck) {
        throw const FormatException('Unexpected stock source');
      }
      final items = data['items'] as List<dynamic>;
      if (items.length != widget.stockItems.length) {
        throw const FormatException('Unexpected stock items');
      }
      final packs = [
        for (final item in items)
          [
            for (final pack in item['packs'] as List<dynamic>)
              _Pack.fromJson(pack),
          ],
      ];
      setState(() => _packs = packs);
    } on Object {
      // A failed lookup is displayed separately from confirmed out-of-stock.
    } finally {
      if (mounted) {
        setState(() {
          _checkingPlace = null;
          _checkedPlace = pharmacy.placeId;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final changes = widget.selectionChanges;
    return changes == null
        ? _buildSheet(context)
        : ListenableBuilder(
            listenable: changes,
            builder: (_, _) => _buildSheet(context),
          );
  }

  Widget _buildSheet(BuildContext context) {
    final p = Palette.of(context);
    final results = _results;
    final mapSnapshot = _mapSnapshot;
    return ReferenceSheet(
      title: 'Nearby pharmacies',
      icon: Icons.local_pharmacy_outlined,
      accent: AppColors.neonGreen,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const UiText(
            'Find Jan Aushadhi Kendras within 5 km, or nearby pharmacies ranked by reviews.',
          ),
          const SizedBox(height: 10),
          if (!_busy && _checkingPlace == null)
            PillButton(
              key: const Key('medicine-access-location'),
              label: 'Use my location',
              icon: Icons.my_location,
              foreground: AppColors.onAccent,
              background: AppColors.primaryRed,
              onTap: _search,
            ),
          const SizedBox(height: 10),
          if (_busy) const Center(child: CircularProgressIndicator()),
          if (_error case final error?)
            UiText(error, key: const Key('medicine-access-error')),
          if (results != null) ...[
            UiText(
              _hasKendras
                  ? 'Jan Aushadhi listings within 5 km'
                  : 'No Jan Aushadhi listings found within 5 km',
            ),
            if (results.isEmpty)
              const UiText('No pharmacy listings found within 5 km.'),
            if (mapSnapshot != null)
              TextButton(
                onPressed: () => openReferenceUri(
                  context,
                  Uri.https('www.openstreetmap.org', '/copyright'),
                  launcher: widget.launcher,
                ),
                child: Text('© OpenStreetMap contributors · $mapSnapshot'),
              ),
            if (results.any((pharmacy) => pharmacy.phone != null))
              const UiText(
                'Call the pharmacy to confirm availability, prices and discounts.',
              ),
            for (final pharmacy in results)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: GlassPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pharmacy.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (pharmacy.address.isNotEmpty) Text(pharmacy.address),
                      Text('${pharmacy.distanceKm.toStringAsFixed(1)} km'),
                      if (pharmacy.rating case final rating?)
                        UiText('$rating ★ · ${pharmacy.ratingCount} reviews'),
                      if (mapSnapshot == null)
                        Text(
                          'Google Maps',
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 12,
                            color: p.isDark
                                ? Colors.white
                                : const Color(0xFF5E5E5E),
                          ),
                        ),
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: () => openReferenceUri(
                              context,
                              mapSnapshot == null
                                  ? pharmacy.maps
                                  : pharmacy.osm,
                              launcher: widget.launcher,
                            ),
                            child: const UiText('Open in Maps'),
                          ),
                          if (pharmacy.phone case final phone?)
                            TextButton(
                              onPressed: () => openReferenceUri(
                                context,
                                Uri(scheme: 'tel', path: phone),
                              ),
                              child: const UiText('Call pharmacy'),
                            ),
                        ],
                      ),
                      if (pharmacy.stockCheck != null) _stockPanel(pharmacy),
                    ],
                  ),
                ),
              ),
          ],
          TextButton(
            onPressed: () => openReferenceUri(
              context,
              Uri.https('janaushadhi.gov.in', '/locate-kendra'),
            ),
            child: const UiText('Official Jan Aushadhi locator'),
          ),
          TextButton(
            onPressed: () => openReferenceUri(
              context,
              Uri.https('play.google.com', '/store/apps/details', {
                'id': 'in.gov.pmbjp',
              }),
            ),
            child: const Text('Jan Aushadhi Sugam'),
          ),
          if (results == null || mapSnapshot == null)
            TextButton(
              onPressed: () => openReferenceUri(
                context,
                Uri.https('maps.google.com', '/help/terms_maps/'),
              ),
              child: const UiText('Google Maps terms'),
            ),
        ],
      ),
    );
  }

  Widget _stockPanel(_Pharmacy pharmacy) {
    if (widget.stockItems.isEmpty) {
      return const UiText(
        'Select medicines in Save Money on Meds to check stock.',
      );
    }
    if (!_validSelection) {
      return const UiText('Medicine selection changed. Reopen this screen.');
    }
    if (widget.stockItems.length > 8) {
      return const UiText('Select up to 8 medicines to check stock.');
    }
    final packs = _packs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const UiText(
          'Shares the selected medicine names, strengths and forms with eVitalRx.',
        ),
        TextButton(
          key: Key('medicine-stock-${pharmacy.placeId}'),
          onPressed: _checkingPlace == null
              ? () => _checkStock(pharmacy)
              : null,
          child: UiText(
            pharmacy.stockCheck == 'staging'
                ? 'Check test stock and prices'
                : 'Check stock and prices',
          ),
        ),
        if (_checkingPlace == pharmacy.placeId)
          const CircularProgressIndicator(),
        if (_checkedPlace == pharmacy.placeId)
          if (packs == null)
            const UiText('Could not check stock and prices.')
          else ...[
            UiText(
              pharmacy.stockCheck == 'staging'
                  ? 'eVitalRx test data'
                  : 'Stock and prices from eVitalRx',
            ),
            for (var index = 0; index < packs.length; index++) ...[
              const SizedBox(height: 8),
              Text(
                medicineText(context, widget.stockItems[index].label),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (packs[index].isEmpty) const UiText('No exact product match.'),
              for (final pack in packs[index]) _packDetails(pack),
            ],
          ],
      ],
    );
  }

  Widget _packDetails(_Pack pack) {
    final locale = uiDateLocale(context);
    final currency = NumberFormat.currency(locale: locale, symbol: '₹');
    final discount = NumberFormat.decimalPattern(locale)
      ..maximumFractionDigits = 1;
    final price = pack.price;
    final mrp = pack.mrp;
    final percent = pack.discount;
    return Wrap(
      spacing: 8,
      children: [
        if (pack.product.isNotEmpty) Text(medicineText(context, pack.product)),
        if (pack.description.isNotEmpty) Text(pack.description),
        UiText(switch (pack.inStock) {
          true => 'In stock',
          false => 'Out of stock',
          null => 'Stock unavailable',
        }),
        if (price != null) Text(currency.format(price)),
        if (mrp != null && (price == null || mrp > price))
          Text('${uiCopy(context, 'MRP')} ${currency.format(mrp)}'),
        if (percent != null)
          Text('${uiCopy(context, 'Discount')} ${discount.format(percent)}%'),
      ],
    );
  }
}

class _Pack {
  _Pack.fromJson(Map<String, dynamic> json)
    : product = json['product'] as String? ?? '',
      description = json['description'] as String,
      inStock = json['inStock'] as bool?,
      price = json['priceInr'] as num?,
      mrp = json['mrpInr'] as num?,
      discount = json['discountPercent'] as num?;

  final String product, description;
  final bool? inStock;
  final num? price, mrp, discount;
}

class _Pharmacy {
  _Pharmacy.fromJson(Map<String, dynamic> json)
    : placeId = json['placeId'] as String,
      name = json['name'] as String,
      address = json['address'] as String,
      distanceKm = (json['distanceKm'] as num).toDouble(),
      rating = (json['rating'] as num?)?.toDouble(),
      ratingCount = json['ratingCount'] as int,
      phone = json['phone'] as String?,
      stockCheck = switch (json['stockCheck']) {
        'staging' => 'staging',
        'production' => 'production',
        _ => null,
      };

  final String placeId, name, address;
  final double distanceKm;
  final double? rating;
  final int ratingCount;
  final String? phone, stockCheck;

  Uri get osm => Uri.https(
    'www.openstreetmap.org',
    '/node/${placeId.replaceFirst('osm_', '')}',
  );

  Uri get maps => Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': name,
    'query_place_id': placeId,
  });
}
