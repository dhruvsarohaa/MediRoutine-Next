import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/core/platform/reminders.dart';
import 'package:mediroutine/features/notifications/notification_center_sheet.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/app_notification.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_reminder_service.dart';

void main() {
  late AppStore store;
  const now = Duration.zero;

  Future<void> openCenter(
    WidgetTester tester, {
    ReminderService? reminders,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7).add(now),
    )..load(includeDemoData: true);
    if (reminders != null) await store.attachReminders(reminders);
    tester.view.physicalSize = const Size(390 * 3, 1800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediRoutineApp(
        store: store,
        api: ApiClient(baseUrl: 'http://localhost:8000'),
        launch: const LaunchOptions(noSplash: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-bell')));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationCenterSheet), findsOneWidget);
  }

  testWidgets('shows the seeded alerts like 09_notification_center.jpg', (
    tester,
  ) async {
    await openCenter(tester);
    expect(find.text('Notification Center'), findsOneWidget);
    expect(find.text('Clear All'), findsOneWidget);
    expect(find.text('Refill Medicine Stock'), findsNothing);
    expect(find.byKey(const Key('notif-fire-real')), findsNothing);
    for (final f in ['All Alerts', 'Low Stock', 'Expiring Soon', 'Doctor']) {
      expect(find.text(f), findsOneWidget);
    }
    expect(find.text('Low Stock: Metformin 500 mg'), findsOneWidget);
    expect(find.text('30m ago'), findsOneWidget);
    expect(find.text('Medicine Expiry Warning: Paracetamol'), findsOneWidget);
    expect(find.text('2h ago'), findsOneWidget);
    expect(find.text('Doctor Appointment Tomorrow'), findsOneWidget);
    expect(find.text('Dose Reminder: Vitamin D3'), findsOneWidget);
    expect(find.byKey(const Key('notif-quick-refill')), findsNothing);
    expect(find.byKey(const Key('notif-reorder')), findsNothing);
    expect(find.byTooltip('Dismiss'), findsNWidgets(4));
  });

  testWidgets('filters show one category; empty category message', (
    tester,
  ) async {
    await openCenter(tester);
    await tester.ensureVisible(
      find.byKey(const Key('notif-filter-appointments')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('notif-filter-appointments')));
    await tester.pumpAndSettle();
    expect(find.text('Doctor Appointment Tomorrow'), findsOneWidget);
    expect(find.text('Low Stock: Metformin 500 mg'), findsNothing);

    store.notifications.removeWhere(
      (n) => n.type == NotificationType.doctorAppointment,
    );
    store.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('No Alerts in this Category'), findsOneWidget);
  });

  testWidgets('old saved stock alerts omit the retired refill instruction', (
    tester,
  ) async {
    await openCenter(tester);
    store.notifications
            .firstWhere((n) => n.type == NotificationType.lowStock)
            .message =
        'Only 4 tablets remaining in your medicine kit! Tap 1-Tap Quick Refill to add 30 pills.';
    store.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('4 pills left'), findsOneWidget);
    expect(find.textContaining('Quick Refill'), findsNothing);
  });

  testWidgets('stock alerts open Medicine Schedule without changing stock', (
    tester,
  ) async {
    await openCenter(tester);
    final before = store.medicines.map((m) => m.stockCount).toList();
    await tester.tap(find.byKey(const Key('notif-open-schedule')).first);
    await tester.pumpAndSettle();
    expect(find.byType(NotificationCenterSheet), findsNothing);
    expect(store.selectedTab, 1);
    expect(store.medicines.map((m) => m.stockCount), before);
    expect(
      find.byKey(const Key('schedule-refill-stock')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('Dismiss removes one; Clear All empties and resets the badge', (
    tester,
  ) async {
    await openCenter(tester);
    await tester.tap(find.byKey(const Key('notif-dismiss')).first);
    await tester.pumpAndSettle();
    expect(store.notifications, hasLength(3));

    await tester.tap(find.byKey(const Key('notif-clear-all')));
    await tester.pumpAndSettle();
    expect(store.notifications, isEmpty);
    expect(store.unreadNotificationsCount, 0);
    expect(find.text('No Alerts in this Category'), findsOneWidget);
    expect(find.text('Clear All'), findsNothing);
  });

  testWidgets('Done resets the bell badge and closes', (tester) async {
    await openCenter(tester);
    expect(store.unreadNotificationsCount, 3);
    await tester.tap(find.byKey(const Key('notif-done')));
    await tester.pumpAndSettle();
    expect(store.unreadNotificationsCount, 0);
    expect(find.byType(NotificationCenterSheet), findsNothing);
    expect(find.byKey(const Key('home-bell-badge')), findsNothing);
  });

  testWidgets('reminder status explains web tab-only behavior', (tester) async {
    final service = FakeReminderService(
      currentStatus: const ReminderStatus(
        permission: ReminderPermission.granted,
        inTabOnly: true,
      ),
    );
    await openCenter(tester, reminders: service);
    expect(find.text('Reminders'), findsOneWidget);
    expect(
      find.text(
        'Reminders only work while this tab is open. Use the Android app for reminders when the app is closed.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('reminder-status-action')), findsNothing);
  });

  testWidgets('denied reminder status can request permission and refresh', (
    tester,
  ) async {
    final service = FakeReminderService(
      currentStatus: const ReminderStatus(
        permission: ReminderPermission.denied,
      ),
      permissionResult: const ReminderStatus(
        permission: ReminderPermission.granted,
        exactAllowed: true,
      ),
    );
    await openCenter(tester, reminders: service);
    expect(find.text('Reminders are off'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reminder-status-action')));
    await tester.pumpAndSettle();
    expect(service.permissionRequests, 1);
    expect(find.text('Reminders are on'), findsOneWidget);
  });

  testWidgets('inexact status says reminders may be delayed', (tester) async {
    await openCenter(
      tester,
      reminders: FakeReminderService(
        currentStatus: const ReminderStatus(
          permission: ReminderPermission.granted,
          exactAllowed: false,
        ),
      ),
    );
    expect(
      find.text('Reminders may arrive a few minutes late.'),
      findsOneWidget,
    );
    expect(find.text('Allow exact alarms'), findsOneWidget);
  });

  testWidgets('exact reminders show as on without a permission action', (
    tester,
  ) async {
    await openCenter(
      tester,
      reminders: FakeReminderService(
        currentStatus: const ReminderStatus(
          permission: ReminderPermission.granted,
          exactAllowed: true,
        ),
      ),
    );
    expect(find.text('Reminders are on'), findsOneWidget);
    expect(find.byKey(const Key('reminder-status-action')), findsNothing);
  });

  testWidgets('time zone setup failure pauses reminders and offers retry', (
    tester,
  ) async {
    await openCenter(
      tester,
      reminders: FakeReminderService(
        currentStatus: const ReminderStatus(
          permission: ReminderPermission.granted,
          timeZoneReady: false,
        ),
      ),
    );
    expect(
      find.text(
        'The device time zone could not be read. Reminders are paused.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry reminders'), findsOneWidget);
  });

  testWidgets(
    'Refill Stock logs received quantity without estimating a batch expiry',
    (tester) async {
      await openCenter(tester);
      final expiry = DateTime(2026, 10, 29);
      final received = Medicine(
        name: 'Personal refill medicine',
        dosage: '10 mg',
        assignedMemberId: store.thisPhoneProfile!.id,
        stockCount: 15,
        expiryDate: expiry,
        batchNumber: 'REFILL-TEST',
      );
      store.medicines.add(received);
      await tester.tap(find.byKey(const Key('notif-open-schedule')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('schedule-refill-stock')));
      await tester.pumpAndSettle();
      expect(find.text('Refill Stock'), findsOneWidget);
      expect(find.text('ACTIVE MEDICINES INVENTORY'), findsOneWidget);
      expect(find.text('Batch: REFILL-TEST'), findsOneWidget);
      expect(find.text('Batch: VTD-2201'), findsNothing);
      await tester.tap(find.byKey(Key('refill-btn-${received.id}')));
      await tester.pumpAndSettle();
      expect(received.stockCount, 15);
      await tester.enterText(
        find.byKey(const Key('received-stock-quantity')),
        '12',
      );
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(received.stockCount, 27);
      expect(received.expiryDate, expiry);
      expect(find.text('27 pills left'), findsOneWidget);
    },
  );

  testWidgets(
    'refill prepares only the selected family member’s low-stock medicines',
    (tester) async {
      await openCenter(tester);
      final self = store.thisPhoneProfile!;
      final relative = store.addFamilyMember(
        name: self.name,
        relation: 'Sister',
        age: 35,
        condition: '',
        phone: '5551232020',
      );
      final mine = Medicine(
        name: 'My low stock',
        dosage: '10 mg',
        stockCount: 1,
        assignedMemberId: self.id,
      );
      final low = Medicine(
        name: 'Relative low stock',
        dosage: '20 mg',
        stockCount: 2,
        assignedMemberId: relative.id,
      );
      final enough = Medicine(
        name: 'Relative enough stock',
        dosage: '30 mg',
        stockCount: 15,
        assignedMemberId: relative.id,
      );
      final demo = Medicine(
        name: 'Relative sample',
        dosage: '5 mg',
        stockCount: 0,
        assignedMemberId: relative.id,
        isDemo: true,
      );
      store.medicines.addAll([mine, low, enough, demo]);
      await tester.tap(find.byKey(const Key('notif-open-schedule')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('schedule-refill-stock')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('medicine-access-member')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('medicine-access-member-${relative.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('refill-find-pharmacy')));
      await tester.pumpAndSettle();
      final selected = find.byKey(Key('medicine-access-select-${low.id}'));
      final unselected = find.byKey(Key('medicine-access-select-${enough.id}'));
      expect(tester.widget<Checkbox>(selected).value, true);
      expect(tester.widget<Checkbox>(unselected).value, false);
      expect(
        find.byKey(Key('medicine-access-select-${mine.id}')),
        findsNothing,
      );
      expect(
        find.byKey(Key('medicine-access-select-${demo.id}')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('medicine-access-delivery')));
      await tester.pumpAndSettle();
      expect(find.text('Delivery medicine list'), findsOneWidget);
      expect(find.text('Relative low stock 20 mg'), findsOneWidget);
      expect(find.text('Relative enough stock 30 mg'), findsNothing);
      expect(find.text('My low stock 10 mg'), findsNothing);
      expect(low.stockCount, 2);
    },
  );
}
