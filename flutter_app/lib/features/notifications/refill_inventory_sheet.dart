import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../store/app_store.dart';
import '../savings/family_medicine_picker.dart';
import '../savings/savings_sheet.dart';

class RefillInventorySheet extends StatefulWidget {
  const RefillInventorySheet({super.key});

  @override
  State<RefillInventorySheet> createState() => _RefillInventorySheetState();
}

class _RefillInventorySheetState extends State<RefillInventorySheet> {
  late final _family = context.read<AppStore>().sync.familyCode;
  late String? _memberId = context.read<AppStore>().thisPhoneProfile?.id;

  Future<void> _logStock(
    AppStore store,
    String id,
    String name,
    String memberId,
  ) async {
    int? amount;
    final quantity = await showDialog<int>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const UiText('Log stock received'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name),
              TextField(
                key: const Key('received-stock-quantity'),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                decoration: InputDecoration(
                  labelText: uiCopy(context, 'Quantity received'),
                ),
                onChanged: (text) =>
                    setDialogState(() => amount = int.tryParse(text)),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const UiText('Cancel'),
            ),
            TextButton(
              onPressed: (amount ?? 0) > 0
                  ? () => Navigator.pop(dialog, amount)
                  : null,
              child: const UiText('Save'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        quantity == null ||
        store.sync.familyCode != _family ||
        _memberId != memberId) {
      return;
    }
    final medicine = store.medicineById(id);
    if (medicine == null ||
        medicine.isDemo ||
        !store.medicineBelongsTo(medicine, memberId)) {
      return;
    }
    store.refillMedicine(id, amount: quantity, renewExpiringBatch: false);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final memberId = _memberId;
    final inScope = _family == store.sync.familyCode;
    final medicines = store.medicines
        .where(
          (med) =>
              !med.isDemo &&
              inScope &&
              memberId != null &&
              store.familyMembers.any((member) => member.id == memberId) &&
              store.medicineBelongsTo(med, memberId),
        )
        .toList();
    return IosSheetScaffold(
      title: 'Refill Stock',
      trailing: SheetPillButton(
        label: 'Done',
        bold: true,
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        children: [
          if (!inScope)
            const UiText('Family changed. Reopen this screen.')
          else ...[
            FamilyMedicinePicker(
              store: store,
              memberId: memberId,
              onSelect: (id) => setState(() => _memberId = id),
            ),
            PillButton(
              key: const Key('refill-find-pharmacy'),
              label: 'Find or order medicines',
              icon: Icons.local_pharmacy_outlined,
              foreground: AppColors.onAccent,
              background: AppColors.primaryRed,
              onTap: () => showMedicineSavings(
                context,
                memberId: memberId,
                selectedMedicineIds: {
                  for (final medicine in medicines)
                    if (medicine.isLowStock) medicine.id,
                },
              ),
            ),
          ],
          // List Section header (:310)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: UiText(
              'ACTIVE MEDICINES INVENTORY',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: p.secondary,
                letterSpacing: 0.3,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: p.field,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                if (inScope && memberId != null && medicines.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: UiText('No saved medicines for this family member.'),
                  ),
                for (final (i, med) in medicines.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      color: p.secondary.withValues(alpha: 0.2),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    medicineText(context, med.name),
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: p.text,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  UiText(
                                    '${med.dosage} • ${med.assignedMemberName}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: p.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                UiText(
                                  '${med.stockCount} pills left',
                                  key: Key('refill-stock-${med.id}'),
                                  style: mono(
                                    13,
                                    FontWeight.bold,
                                    med.isLowStock
                                        ? AppColors.alertOrange
                                        : AppColors.neonGreen,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                UiText(
                                  med.expiryStatusString(store.now),
                                  style: mono(
                                    10,
                                    FontWeight.w600,
                                    med.isExpiringSoon(store.now)
                                        ? AppColors.primaryRed
                                        : p.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: UiText(
                                'Batch: ${med.batchNumber}',
                                style: mono(11, FontWeight.w400, p.secondary),
                              ),
                            ),
                            GestureDetector(
                              key: Key('refill-btn-${med.id}'),
                              onTap: () =>
                                  _logStock(store, med.id, med.name, memberId!),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryRed,
                                  borderRadius: BorderRadius.circular(100),
                                ),
                                child: const UiText(
                                  'Log stock received',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
