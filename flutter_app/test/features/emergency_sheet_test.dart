import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mediroutine/core/platform/emergency_location.dart';
import 'package:mediroutine/features/emergency/emergency_sheet.dart';
import 'package:mediroutine/store/app_store.dart';

void main() {
  late AppStore store;
  final launches = <Uri>[];
  Future<void> setup(
    WidgetTester t, {
    bool success = true,
    bool dark = false,
    bool dialSavedContact = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance())
      ..load(includeDemoData: true);
    if (dialSavedContact) {
      store.addEmergencyContact(
        name: 'Anika',
        relationship: 'Friend',
        phone: '5550102030',
      );
    }
    launches.clear();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: MaterialApp(
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: EmergencySheet(
              contactsOnly: dialSavedContact,
              dialContactId: dialSavedContact
                  ? store.emergencyContacts.last.id
                  : null,
              locate: () async => const EmergencyLocation(LocationState.denied),
              launcher: (u) async {
                launches.add(u);
                return success;
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('countdown cancel and manual open use only the dialer', (
    t,
  ) async {
    await setup(t);
    expect(find.text('Location permission denied'), findsOneWidget);
    await t.tap(find.byKey(const Key('sos-start')));
    await t.pump();
    expect(find.text('5'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('1'), findsOneWidget);
    await t.tap(find.text('CANCEL'));
    await t.pump(const Duration(seconds: 2));
    expect(launches, isEmpty);
    await t.tap(find.byKey(const Key('sos-start')));
    await t.pump();
    await t.tap(find.text('OPEN NOW'));
    await t.pump();
    expect(launches.single.toString(), 'tel:112');
    await t.pump(const Duration(seconds: 6));
    expect(launches, hasLength(1));
  });
  testWidgets('fifth second launches once; disposal cancels timer', (t) async {
    await setup(t);
    await t.tap(find.byKey(const Key('sos-start')));
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(launches.single.toString(), 'tel:112');
    await t.tap(find.byKey(const Key('sos-start')));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
    expect(launches, hasLength(1));
  });
  testWidgets('Call confirmation can cancel or open dialer', (t) async {
    await setup(t);
    await t.scrollUntilVisible(find.text('Call Emergency'), 150);
    await t.tap(find.text('Call Emergency'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(launches, isEmpty);
    await t.tap(find.text('Call Emergency'));
    await t.pumpAndSettle();
    await t.tap(find.text('Open dialer'));
    await t.pumpAndSettle();
    expect(launches.single.scheme, 'tel');
  });
  testWidgets(
    'voice contact handoff waits for confirmation then opens only its number',
    (t) async {
      await setup(t, dialSavedContact: true);
      expect(find.text('Call 5550102030?'), findsOneWidget);
      expect(launches, isEmpty);
      await t.tap(find.text('Open dialer'));
      await t.pumpAndSettle();
      expect(launches.single.toString(), 'tel:5550102030');
      expect(find.byKey(const Key('sos-start')), findsNothing);
    },
  );
  testWidgets('SMS only composes a draft without invented coordinates', (
    t,
  ) async {
    await setup(t);
    await t.scrollUntilVisible(find.text('Share Location'), 150);
    await t.pumpAndSettle();
    await t.tap(find.text('Share Location'));
    await t.pumpAndSettle();
    expect(launches.single.scheme, 'sms');
    expect(
      launches.single.queryParameters['body'],
      contains('Location: Location unavailable'),
    );
    await t.scrollUntilVisible(find.byKey(const Key('sos-status')), 100);
    await t.pumpAndSettle();
    expect(find.textContaining('Review the draft'), findsOneWidget);
  });
  testWidgets('launcher failure shows honest status and copyable SMS draft', (
    t,
  ) async {
    await setup(t, success: false);
    await t.tap(find.byKey(const Key('sos-start')));
    await t.pump();
    await t.tap(find.text('OPEN NOW'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('sos-status')), 150);
    expect(find.textContaining('Could not open the dialer'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Share Location'), 150);
    await t.tap(find.text('Share Location'));
    await t.pumpAndSettle();
    expect(find.text('SMS draft'), findsOneWidget);
    expect(find.text('Copy draft'), findsOneWidget);
  });
  testWidgets('Medical Info shows entered fields and medicine details', (
    t,
  ) async {
    await setup(t);
    await t.scrollUntilVisible(find.text('Medical Info'), 150);
    await t.tap(find.text('Medical Info'));
    await t.pumpAndSettle();
    expect(find.byType(MedicalInfoSheet), findsOneWidget);
    expect(find.text(store.userName), findsOneWidget);
    expect(find.text(store.userAllergies), findsOneWidget);
    expect(
      find.text('User-entered information (medical review)'),
      findsOneWidget,
    );
  });
  testWidgets('contacts can be added and removed with store persistence', (
    t,
  ) async {
    await setup(t);
    final count = store.emergencyContacts.length;
    await t.scrollUntilVisible(find.text('Add emergency contact'), 250);
    await t.tap(find.text('Add emergency contact'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'Test Contact');
    await t.enterText(
      find.widgetWithText(TextField, 'Phone Number'),
      '1234567890',
    );
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(store.emergencyContacts.length, count + 1);
    await t.scrollUntilVisible(find.text('Test Contact'), 200);
    await t.longPress(find.text('Test Contact'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect(store.emergencyContacts.length, count);
  });
  testWidgets('dark sheet has readable actions and unavailable location', (
    t,
  ) async {
    await setup(t, dark: true);
    expect(find.text('Location permission denied'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('leaving the foreground cancels a running countdown', (t) async {
    await setup(t);
    await t.tap(find.byKey(const Key('sos-start')));
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump(const Duration(seconds: 6));
    expect(launches, isEmpty);
    expect(find.text('CANCEL'), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
