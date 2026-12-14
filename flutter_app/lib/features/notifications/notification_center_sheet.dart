import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/platform/reminders.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/app_notification.dart';
import '../../store/app_store.dart';
import 'notification_style.dart';

/// `store.showingNotificationCenter = true` (Home bell).
Future<void> showNotificationCenter(BuildContext context) =>
    showIosSheet(context, (_) => const NotificationCenterSheet());

/// Filter pills (NotificationCenterView.swift:13-18).
enum NotificationFilter {
  all('All Alerts'),
  lowStock('Low Stock'),
  expiry('Expiring Soon'),
  appointments('Doctor');

  const NotificationFilter(this.label);

  final String label;
}

/// `NotificationCenterView` (Views/NotificationCenterView.swift:3-208).
class NotificationCenterSheet extends StatefulWidget {
  const NotificationCenterSheet({super.key});

  @override
  State<NotificationCenterSheet> createState() =>
      _NotificationCenterSheetState();
}

class _NotificationCenterSheetState extends State<NotificationCenterSheet> {
  NotificationFilter _filter = NotificationFilter.all;

  /// `filteredNotifications` (:20-31).
  List<AppNotification> _filtered(AppStore s) => switch (_filter) {
    NotificationFilter.all => s.notifications,
    NotificationFilter.lowStock =>
      s.notifications
          .where((n) => n.type == NotificationType.lowStock)
          .toList(),
    NotificationFilter.expiry =>
      s.notifications
          .where((n) => n.type == NotificationType.expiryAlert)
          .toList(),
    NotificationFilter.appointments =>
      s.notifications
          .where((n) => n.type == NotificationType.doctorAppointment)
          .toList(),
  };

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final items = _filtered(store);

    return IosSheetScaffold(
      title: 'Notification Center',
      leading: store.notifications.isEmpty
          ? null
          : SheetPillButton(
              key: const Key('notif-clear-all'),
              label: 'Clear All',
              color: p.secondary,
              fontSize: 14,
              weight: FontWeight.w600,
              onTap: store.clearAllNotifications,
            ),
      trailing: SheetPillButton(
        key: const Key('notif-done'),
        label: 'Done',
        bold: true,
        onTap: () {
          store.markNotificationsSeen();
          Navigator.of(context).pop();
        },
      ),
      child: Column(
        children: [
          _ReminderStatusCard(store: store),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final f in NotificationFilter.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: Key('notif-filter-${f.name}'),
                      selected: _filter == f,
                      selectedColor: p.accentSurface,
                      backgroundColor: p.card,
                      showCheckmark: false,
                      side: BorderSide(
                        color: _filter == f ? Colors.transparent : p.line,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      label: UiText(f.label),
                      labelStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _filter == f ? p.accent : p.secondary,
                      ),
                      onSelected: (_) {
                        Haptics.light();
                        setState(() => _filter = f);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // List (:124-162)
          Expanded(
            child: items.isEmpty
                ? _Empty(p: p)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final n = items[i];
                      return NotificationCard(
                        key: ValueKey(n.id),
                        notification: n,
                        now: store.now,
                        onOpenSchedule: () {
                          store.markNotificationsSeen();
                          store.selectedTab = 1;
                          Navigator.of(context).pop();
                        },
                        onDismiss: () => store.dismissNotification(n.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReminderStatusCard extends StatelessWidget {
  const _ReminderStatusCard({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final status = store.reminderStatus;
    final String message;
    final String? action;
    final IconData icon;
    if (status.inTabOnly) {
      message = 'Reminders only work while this tab is open. Use the Android app for reminders when the app is closed.';
      action = null;
      icon = Icons.language;
    } else if (status.permission == ReminderPermission.granted &&
        !status.timeZoneReady) {
      message = 'The device time zone could not be read. Reminders are paused.';
      action = 'Retry reminders';
      icon = Icons.schedule;
    } else if (status.permission == ReminderPermission.granted &&
        status.exactAllowed) {
      message = 'Reminders are on';
      action = null;
      icon = Icons.notifications_active;
    } else if (status.permission == ReminderPermission.granted) {
      message = 'Reminders may arrive a few minutes late.';
      action = 'Allow exact alarms';
      icon = Icons.alarm;
    } else if (status.permission == ReminderPermission.denied) {
      message = 'Reminders are off';
      action = 'Allow reminders';
      icon = Icons.notifications_off;
    } else {
      message = 'Reminders are not available on this platform.';
      action = null;
      icon = Icons.notifications_off;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        key: const Key('reminder-status-card'),
        padding: const EdgeInsets.all(12),
        decoration: liquidGlassDecoration(
          radius: 16,
          elevation: 2,
          dark: p.isDark,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: p.secondary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      UiText(
                        'Reminders',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      UiText(
                        message,
                        style: TextStyle(fontSize: 12, color: p.secondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: PillButton(
                  key: const Key('reminder-status-action'),
                  label: action,
                  foreground: p.accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  onTap: store.requestReminderPermission,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.p});

  final Palette p;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 40, 30, 0),
      child: Column(
        children: [
          Icon(
            Icons.notifications_off_outlined,
            size: 40,
            color: p.secondary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 12),
          UiText(
            'No Alerts in this Category',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: p.text,
            ),
          ),
        ],
      ),
    );
  }
}

class NotificationCard extends StatelessWidget {
  const NotificationCard({
    super.key,
    required this.notification,
    required this.now,
    required this.onOpenSchedule,
    required this.onDismiss,
  });

  final AppNotification notification;
  final DateTime now;
  final VoidCallback onOpenSchedule;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final n = notification;
    final separator = n.title.indexOf(': ');
    final medicineTitle = n.relatedMedicineId != null && separator > 0
        ? '${n.title.substring(0, separator + 2)}${medicineText(context, n.title.substring(separator + 2))}'
        : n.title;
    // Alerts created before stock moved can still be saved locally.
    final oldStockCount = n.type == NotificationType.lowStock
        ? RegExp(r'^Only (\d+) (?:pills left|tablets remaining)\b')
              .firstMatch(n.message)
              ?.group(1)
        : null;
    final message = oldStockCount == null
        ? n.message
        : '$oldStockCount pills left';
    final showSchedule =
        n.relatedMedicineId != null &&
        (n.type == NotificationType.lowStock ||
            n.type == NotificationType.expiryAlert);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: liquidGlassDecoration(
        radius: 12,
        elevation: 0,
        dark: p.isDark,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: n.type.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                n.type.icon,
                size: 17,
                color: p.isDark ? p.secondary : n.type.color,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(
                  medicineTitle,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 4),
                UiText(
                  n.timeAgoString(now),
                  style: mono(11, FontWeight.w500, p.secondary),
                ),
                const SizedBox(height: 4),
                UiText(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: p.secondary,
                  ),
                ),
                if (showSchedule)
                  TextButton.icon(
                    key: const Key('notif-open-schedule'),
                    onPressed: onOpenSchedule,
                    style: TextButton.styleFrom(
                      foregroundColor: p.accent,
                      padding: EdgeInsets.zero,
                    ),
                    icon: const Icon(Icons.chevron_right, size: 16),
                    label: const UiText('Medicine Schedule'),
                    iconAlignment: IconAlignment.end,
                  ),
              ],
            ),
          ),
          IconButton(
            key: const Key('notif-dismiss'),
            tooltip: uiCopy(context, 'Dismiss'),
            onPressed: onDismiss,
            icon: Icon(Icons.close, size: 16, color: p.secondary),
          ),
        ],
      ),
    );
  }
}
