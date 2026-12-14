import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/vital.dart';
import '../../store/app_store.dart';

Future<void> showAddVitalSheet(
  BuildContext context, {
  VitalType? initialType,
  bool empty = false,
}) => showIosSheet<void>(
  context,
  (_) => AddVitalSheet(initialType: initialType, empty: empty),
);

/// Parses a typed number like Swift's `Double(String)` but rejects NaN/Infinity and negatives,
/// which Swift would store and then crash on (`Int(.nan)`). Returns null when not usable.
double? parseVitalNumber(String text) {
  final v = double.tryParse(text.trim());
  if (v == null || !v.isFinite || v < 0) return null;
  return v;
}

/// `AddVitalSheetView` (HealthTrackerView.swift:482-540).
/// Differences from Swift: an unusable value shows a message instead of silently closing, the
/// diastolic number is only stored for Blood Pressure, and Blood Pressure needs both numbers.
class AddVitalSheet extends StatefulWidget {
  const AddVitalSheet({super.key, this.initialType, this.empty = false});

  final VitalType? initialType;
  final bool empty;

  @override
  State<AddVitalSheet> createState() => _AddVitalSheetState();
}

class _AddVitalSheetState extends State<AddVitalSheet> {
  late VitalType _type = widget.initialType ?? VitalType.heartRate;
  late final _value = TextEditingController(text: widget.empty ? '' : '72');
  late final _secondary = TextEditingController(text: widget.empty ? '' : '76');
  final _notes = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    for (final c in [_value, _secondary, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final value = parseVitalNumber(_value.text);
    final isBp = _type == VitalType.bloodPressure;
    final secondary = isBp ? parseVitalNumber(_secondary.text) : null;
    // Without a diastolic number the original status rule assumes 80 and labels any systolic "High".
    if (value == null || (isBp && secondary == null)) {
      setState(() => _invalid = true);
      return;
    }
    context.read<AppStore>().addVital(
      type: _type,
      value: value,
      secondary: secondary,
      notes: _notes.text,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);

    InputDecoration deco(String hint) => InputDecoration(
      hintText: uiCopy(context, hint),
      hintStyle: TextStyle(color: p.secondary.withValues(alpha: 0.5)),
      border: InputBorder.none,
      isDense: true,
      contentPadding: EdgeInsets.zero,
    );

    return IosSheetScaffold(
      title: 'Log Vital',
      leading: SheetPillButton(
        label: 'Cancel',
        onTap: () => Navigator.of(context).pop(),
      ),
      trailing: SheetPillButton(
        key: const Key('vital-save'),
        label: 'Save',
        color: AppColors.primaryRed,
        bold: true,
        onTap: _save,
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 4),
        children: [
          FormSection(
            header: 'Biometric Category',
            children: [
              Row(
                children: [
                  Expanded(
                    child: UiText(
                      'Type',
                      style: TextStyle(fontSize: 17, color: p.text),
                    ),
                  ),
                  PopupMenuButton<VitalType>(
                    key: const Key('vital-type'),
                    onSelected: (t) => setState(() => _type = t),
                    itemBuilder: (_) => [
                      for (final t in VitalType.values)
                        PopupMenuItem(value: t, child: UiText(t.value)),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UiText(
                          _type.value,
                          style: const TextStyle(
                            fontSize: 17,
                            color: Color(0xFF007AFF),
                          ),
                        ),
                        const Icon(
                          Icons.unfold_more,
                          size: 18,
                          color: Color(0xFF007AFF),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          FormSection(
            header: 'Value (${_type.unit})',
            children: [
              TextField(
                key: const Key('vital-value'),
                controller: _value,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_invalid) setState(() => _invalid = false);
                },
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
                decoration: deco('Value'),
              ),
              if (_type == VitalType.bloodPressure)
                TextField(
                  key: const Key('vital-secondary'),
                  controller: _secondary,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                  decoration: deco('Diastolic (e.g. 76)'),
                ),
            ],
          ),
          if (_invalid)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
              child: UiText(
                _type == VitalType.bloodPressure
                    ? 'Enter both numbers (0 or more) to save this reading.'
                    : 'Enter a valid number (0 or more) to save this reading.',
                key: const Key('vital-error'),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.primaryRed,
                ),
              ),
            ),
          FormSection(
            header: 'Clinical Notes / Context',
            children: [
              TextField(
                key: const Key('vital-notes'),
                controller: _notes,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: p.text,
                ),
                decoration: deco('e.g. Resting after morning walk'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
