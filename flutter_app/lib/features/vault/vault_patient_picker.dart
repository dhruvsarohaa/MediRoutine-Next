import 'package:material_ui/material_ui.dart';

import '../../core/i18n/ui_text.dart';
import '../../core/theme/app_theme.dart';
import '../../models/family_member.dart';
import '../../store/app_store.dart';

class VaultPatientPicker extends StatelessWidget {
  const VaultPatientPicker({
    super.key,
    required this.store,
    required this.value,
    required this.onChanged,
    this.allowAll = false,
  });

  static const all = '*';
  static const unassigned = '?';
  final AppStore store;
  final String value;
  final ValueChanged<String> onChanged;
  final bool allowAll;

  static FamilyMember? member(AppStore store, String id) =>
      store.familyMembers.where((person) => person.id == id).firstOrNull;

  static String label(AppStore store, String id) {
    if (id == all) return 'All profiles';
    if (id == unassigned) return 'Choose patient';
    final person = member(store, id);
    if (person == null) return 'My records';
    return store.isThisPhone(person)
        ? 'My records'
        : store.memberPickerLabel(person);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return PopupMenuButton<String>(
      tooltip: uiCopy(context, 'Choose patient'),
      onSelected: onChanged,
      itemBuilder: (_) => [
        if (allowAll)
          const PopupMenuItem(value: all, child: UiText('All profiles')),
        PopupMenuItem(
          value: store.personalVaultPatientId ?? '',
          child: const UiText('My records'),
        ),
        for (final person in store.familyMembers.where(
          (p) => !store.isThisPhone(p),
        ))
          PopupMenuItem(
            value: person.id,
            child: Text(store.memberPickerLabel(person)),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: p.card,
          border: Border.all(color: p.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_outline, color: p.secondary, size: 18),
            const SizedBox(width: 7),
            Flexible(
              child: UiText(
                label(store, value),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 7),
            Icon(Icons.keyboard_arrow_down, color: p.secondary, size: 18),
          ],
        ),
      ),
    );
  }
}
