import 'package:material_ui/material_ui.dart';

import '../../core/i18n/ui_text.dart';
import '../../store/app_store.dart';

class FamilyMedicinePicker extends StatelessWidget {
  const FamilyMedicinePicker({
    super.key,
    required this.store,
    required this.memberId,
    required this.onSelect,
    this.keyPrefix = 'medicine-access-member',
  });

  final AppStore store;
  final String? memberId;
  final ValueChanged<String> onSelect;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final member = store.familyMembers
        .where((p) => p.id == memberId)
        .firstOrNull;
    return PopupMenuButton<String>(
      key: Key(keyPrefix),
      tooltip: uiCopy(context, 'Family member'),
      enabled: store.familyMembers.isNotEmpty,
      onSelected: onSelect,
      itemBuilder: (_) => [
        for (final profile in store.familyMembers)
          PopupMenuItem(
            key: Key('$keyPrefix-${profile.id}'),
            value: profile.id,
            child: Text(store.memberPickerLabel(profile)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            const Icon(Icons.person_outline, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: member == null
                  ? const UiText('Choose a family member')
                  : Text(store.memberPickerLabel(member)),
            ),
            const Icon(Icons.expand_more),
          ],
        ),
      ),
    );
  }
}
