import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/i18n/ui_text.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/platform/reminders.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../store/app_store.dart';

Future<void> showInTabReminderPrompt(
  BuildContext context,
  ReminderRequest reminder, {
  DateTime? date,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) => Dialog(
    backgroundColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 24),
    child: GlassPanel(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('MEDICINE REMINDER'),
          const SizedBox(height: 8),
          Text(
            medicineText(context, reminder.medicineName),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text('${reminder.title}\n${reminder.body}'),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: 'Taken',
                  foreground: AppColors.onAccent,
                  background: AppColors.neonGreen,
                  onTap: () {
                    context.read<AppStore>().handleReminderResponse(
                      ReminderResponse(
                        doseId: reminder.doseId,
                        medicineName: reminder.medicineName,
                        action: ReminderAction.taken,
                        date: date,
                      ),
                    );
                    Navigator.pop(dialogContext);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: 'Skip',
                  foreground: AppColors.primaryRed,
                  onTap: () {
                    context.read<AppStore>().handleReminderResponse(
                      ReminderResponse(
                        doseId: reminder.doseId,
                        medicineName: reminder.medicineName,
                        action: ReminderAction.skipped,
                        date: date,
                      ),
                    );
                    Navigator.pop(dialogContext);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  ),
);
