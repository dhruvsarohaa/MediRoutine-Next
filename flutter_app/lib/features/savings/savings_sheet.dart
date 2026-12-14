import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n/ui_text.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/medicine.dart';
import '../../store/app_store.dart';
import 'family_medicine_picker.dart';
import 'nearby_pharmacy_sheet.dart';

Future<void> showMedicineSavings(
  BuildContext context, {
  String query = '',
  String? memberId,
  Set<String> selectedMedicineIds = const {},
}) => showIosSheet<void>(
  context,
  (_) => MedicineSavingsSheet(
    initialQuery: query,
    initialMemberId: memberId,
    initialMedicineIds: selectedMedicineIds,
  ),
);

class MedicineSavingsSheet extends StatefulWidget {
  const MedicineSavingsSheet({
    super.key,
    this.initialQuery = '',
    this.initialMemberId,
    this.initialMedicineIds = const {},
    this.launcher,
  });

  final String initialQuery;
  final String? initialMemberId;
  final Set<String> initialMedicineIds;
  final Future<bool> Function(Uri)? launcher;

  @override
  State<MedicineSavingsSheet> createState() => _MedicineSavingsSheetState();
}

class _MedicineSavingsSheetState extends State<MedicineSavingsSheet> {
  late final _search = TextEditingController(text: widget.initialQuery);
  late final _family = context.read<AppStore>().sync.familyCode;
  late String? _memberId =
      widget.initialMemberId ?? context.read<AppStore>().thisPhoneProfile?.id;
  late final _quantities = <String, int>{
    for (final id in widget.initialMedicineIds) id: 1,
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _changeQuantity(String id, int quantity) {
    setState(() {
      if (quantity <= 0) {
        _quantities.remove(id);
      } else {
        _quantities[id] = quantity;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final memberId = _memberId;
    final inScope = store.sync.familyCode == _family;
    final medicines =
        memberId == null ||
            !inScope ||
            !store.familyMembers.any((p) => p.id == memberId)
        ? const <Medicine>[]
        : store.medicines
              .where((m) => !m.isDemo && store.medicineBelongsTo(m, memberId))
              .toList();
    final query = _search.text.trim().toLowerCase();
    final visible = medicines.where(
      (medicine) => [
        _medicineLabel(medicine),
        '${medicineText(context, medicine.name)} ${medicine.dosage}',
      ].any((label) => label.toLowerCase().contains(query)),
    );
    final items = [
      for (final medicine in medicines)
        if (_quantities[medicine.id] case final quantity?)
          (
            id: medicine.id,
            label: _medicineLabel(medicine),
            stockLabel: _stockLabel(medicine),
            form: medicine.form.value,
            quantity: quantity,
          ),
    ];
    bool selectionIsCurrent() =>
        store.sync.familyCode == _family &&
        _memberId == memberId &&
        store.familyMembers.any((p) => p.id == memberId) &&
        items.every((item) {
          final medicine = store.medicineById(item.id);
          return medicine != null &&
              !medicine.isDemo &&
              store.medicineBelongsTo(medicine, memberId!) &&
              _medicineLabel(medicine) == item.label &&
              _stockLabel(medicine) == item.stockLabel &&
              medicine.form.value == item.form;
        });

    return ReferenceSheet(
      title: 'Save Money on Meds',
      icon: Icons.sell_outlined,
      accent: AppColors.neonGreen,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (!inScope)
            const UiText('Family changed. Reopen this screen.')
          else ...[
            FamilyMedicinePicker(
              store: store,
              memberId: memberId,
              onSelect: (id) => setState(() {
                _memberId = id;
                _quantities.clear();
                _search.clear();
              }),
            ),
            if (memberId != null) ...[
              TextField(
                key: const Key('savings-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: uiCopy(context, 'Search saved medicines'),
                ),
              ),
              const SizedBox(height: 12),
              if (visible.isEmpty)
                UiText(
                  query.isEmpty
                      ? 'No saved medicines for this family member.'
                      : 'No saved medicines match this search.',
                ),
              for (final medicine in visible) _medicineRow(context, medicine),
            ],
            const SizedBox(height: 12),
            PillButton(
              key: const Key('medicine-access-nearby'),
              label: 'Find nearby pharmacies',
              icon: Icons.local_pharmacy_outlined,
              foreground: AppColors.onAccent,
              background: AppColors.primaryRed,
              onTap: () => showIosSheet<void>(
                context,
                (_) => NearbyPharmacySheet(
                  stockItems: [
                    for (final item in items)
                      (label: item.stockLabel, form: item.form),
                  ],
                  selectionIsCurrent: selectionIsCurrent,
                  selectionChanges: store,
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('medicine-access-delivery'),
              label: const UiText('Check online prices'),
              icon: const Icon(Icons.shopping_bag_outlined),
              onPressed: items.isEmpty
                  ? null
                  : () => showIosSheet<void>(
                      context,
                      (_) => _MedicineDeliverySheet(
                        items: items,
                        stillCurrent: selectionIsCurrent,
                        launcher: widget.launcher,
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _medicineRow(BuildContext context, Medicine medicine) {
    final quantity = _quantities[medicine.id] ?? 0;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        key: Key('medicine-access-select-${medicine.id}'),
        value: quantity > 0,
        onChanged: (value) =>
            _changeQuantity(medicine.id, value == true ? 1 : 0),
      ),
      title: Text(medicineText(context, medicine.name)),
      subtitle: Text(
        '${medicine.dosage} · ${uiCopy(context, medicine.form.value)}',
      ),
      trailing: quantity == 0
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: uiCopy(context, 'Decrease quantity'),
                  onPressed: () => _changeQuantity(medicine.id, quantity - 1),
                  icon: const Icon(Icons.remove),
                ),
                Text('$quantity'),
                IconButton(
                  tooltip: uiCopy(context, 'Increase quantity'),
                  onPressed: quantity >= 999
                      ? null
                      : () => _changeQuantity(medicine.id, quantity + 1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
    );
  }
}

String _medicineLabel(Medicine medicine) =>
    medicine.dosage.trim().isEmpty ||
        medicine.name.toLowerCase().contains(
          medicine.dosage.trim().toLowerCase(),
        )
    ? medicine.name
    : '${medicine.name} ${medicine.dosage}';

String _stockLabel(Medicine medicine) {
  final name = medicine.name.trim();
  final strength = medicine.dosage.trim();
  final match = RegExp(
    r'^(\d+(?:\.\d+)?)\s*(mcg|µg|mg|g|ml|iu|%)$',
    caseSensitive: false,
  ).firstMatch(strength);
  // Keep usage instructions and other dosage notes out of the provider lookup.
  if (match == null) return name;
  final amount = RegExp.escape(match[1]!);
  final unit = RegExp.escape(match[2]!);
  final strengthInName = RegExp(
    '(?:^|[^0-9.])$amount\\s*$unit(?![a-z0-9%])',
    caseSensitive: false,
  );
  if (strengthInName.hasMatch(name)) return name;
  final baseName = name.replaceFirst(
    RegExp('\\s+${medicine.form.value}\$', caseSensitive: false),
    '',
  );
  final brand = baseName.replaceFirst(RegExp('\\s+$amount\$'), '');
  return '$brand $strength';
}

typedef _DeliveryItem = ({
  String id,
  String label,
  String stockLabel,
  String form,
  int quantity,
});

class _MedicineDeliverySheet extends StatelessWidget {
  const _MedicineDeliverySheet({
    required this.items,
    required this.stillCurrent,
    this.launcher,
  });

  final List<_DeliveryItem> items;
  final bool Function() stillCurrent;
  final Future<bool> Function(Uri)? launcher;

  Future<void> _copy(BuildContext context) async {
    if (!stillCurrent()) return;
    final text = [
      for (final item in items)
        '${item.label} · ${item.form} · ×${item.quantity}',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: UiText('Medicine list copied.')));
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    if (!stillCurrent()) return;
    await openReferenceUri(
      context,
      uri,
      launcher:
          launcher ??
          (url) => launchUrl(url, mode: LaunchMode.externalApplication),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ReferenceSheet(
      title: 'Delivery medicine list',
      icon: Icons.shopping_bag_outlined,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const UiText(
            'Use this list to add the exact medicines on the pharmacy site. Check stock, pack size and price there before paying.',
          ),
          const SizedBox(height: 8),
          for (final item in items) ...[
            ListTile(
              title: Text(item.label),
              subtitle: UiText(item.form),
              trailing: Text('×${item.quantity}'),
            ),
            Wrap(
              children: [
                TextButton(
                  key: Key('medicine-online-tata-${item.id}'),
                  onPressed: () => _open(
                    context,
                    Uri.https('www.1mg.com', '/search/all', {
                      'name': _onlineSearch(item),
                    }),
                  ),
                  child: const UiText('Open Tata 1mg'),
                ),
                TextButton(
                  key: Key('medicine-online-apollo-${item.id}'),
                  onPressed: () => _open(
                    context,
                    Uri(
                      scheme: 'https',
                      host: 'www.apollopharmacy.in',
                      pathSegments: ['search-medicines', _onlineSearch(item)],
                    ),
                  ),
                  child: const UiText('Open Apollo Pharmacy'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          TextButton.icon(
            key: const Key('medicine-access-copy-list'),
            onPressed: () => _copy(context),
            icon: const Icon(Icons.copy),
            label: const UiText('Copy medicine list'),
          ),
        ],
      ),
    );
  }
}

String _onlineSearch(_DeliveryItem item) =>
    item.stockLabel.toLowerCase().endsWith(' ${item.form}')
    ? item.stockLabel
    : '${item.stockLabel} ${item.form}';
