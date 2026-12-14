import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/core/sync/sync_service.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';

void main() {
  late AppStore store;
  late FakeCloud cloud;

  Future<void> pumpFamily(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    cloud = FakeCloud();
    await store.attachSync(FakeSyncService(cloud));
    store.selectedTab = 5;
    tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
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
  }

  testWidgets(
    'Ask Voice uses the existing create, leave, and join confirmation flows',
    (tester) async {
      const tts = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        tts,
        (call) async => call.method == 'getLanguages' ? <String>[] : 1,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(tts, null));
      await pumpFamily(tester);
      store.selectedTab = 0;
      await tester.pumpAndSettle();

      Future<void> send(String question) async {
        final trigger = find.byKey(const Key('home-ask-voice'));
        await tester.ensureVisible(trigger);
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), question);
        await tester.pump();
        await tester.tap(find.byKey(const Key('voice-send')));
        await tester.pumpAndSettle();
      }

      Future<void> closeSheet() async {
        await tester.tap(find.text('Close').last);
        await tester.pumpAndSettle();
      }

      await send('Create a family');
      expect(store.sync.familyCode, isNull);
      await tester.tap(find.byKey(const Key('agent-confirm-yes')));
      await tester.pumpAndSettle();
      expect(store.sync.familyCode, isNotNull);
      expect(find.byKey(const Key('family-code')), findsOneWidget);
      await closeSheet();

      await send('Leave my family');
      expect(store.sync.familyCode, isNotNull);
      expect(find.text('Tap again to leave'), findsOneWidget);
      await tester.tap(find.byKey(const Key('family-leave')));
      await tester.pumpAndSettle();
      expect(store.sync.familyCode, isNull);
      expect(store.medicines, isNotEmpty);
      await closeSheet();

      final invite = await FakeSyncService(cloud).createFamily({
        'medicines': [],
        'schedule': [],
        'family': [],
        'contacts': [],
      });
      await send('Join family with code ${formatFamilyCode(invite)}');
      expect(find.byKey(const Key('confirm-family-join')), findsOneWidget);
      expect(store.sync.familyCode, isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.medicines, isNotEmpty);
      final saved = store.voiceInteractions.firstWhere(
        (turn) => turn.userQuestion.startsWith('Join family'),
      );
      expect(saved.userQuestion, contains('[code]'));
      expect(saved.userQuestion, isNot(contains(formatFamilyCode(invite))));
      await tester.tap(find.byKey(const Key('family-join')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-family-join')));
      await tester.pumpAndSettle();
      expect(store.sync.familyCode, invite);
      expect(store.medicines, isEmpty);
    },
  );

  testWidgets('create a family shows the code; leaving returns to the start', (
    tester,
  ) async {
    await pumpFamily(tester);
    expect(find.text('Family sync'), findsOneWidget);
    await tester.tap(find.byKey(const Key('family-sync-card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('family-create')), findsOneWidget);

    await tester.tap(find.byKey(const Key('family-create')));
    await tester.pumpAndSettle();
    final code = store.sync.familyCode!;
    expect(find.text(formatFamilyCode(code)), findsOneWidget);
    expect(find.byKey(const Key('family-sync-status')), findsOneWidget);

    await tester.tap(find.byKey(const Key('family-leave')));
    await tester.pumpAndSettle();
    expect(find.text('Tap again to leave'), findsOneWidget);
    await tester.tap(find.byKey(const Key('family-leave')));
    await tester.pumpAndSettle();
    expect(store.sync.familyCode, isNull);
    expect(find.byKey(const Key('family-create')), findsOneWidget);
  });

  testWidgets('the name is required and saved on this phone only', (
    tester,
  ) async {
    await pumpFamily(tester);
    await tester.tap(find.byKey(const Key('family-sync-card')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('family-your-name')), '  ');
    await tester.tap(find.byKey(const Key('family-create')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('family-sync-error')), findsOneWidget);
    expect(store.sync.familyCode, isNull);

    await tester.enterText(find.byKey(const Key('family-your-name')), 'Sarita');
    await tester.tap(find.byKey(const Key('family-create')));
    await tester.pumpAndSettle();
    expect(store.userName, 'Sarita');
    expect(store.sync.familyCode, isNotNull);
    await tester.enterText(
      find.byKey(const Key('family-your-name')),
      'Sarita Devi',
    );
    await tester.tap(find.byKey(const Key('family-save-name')));
    await tester.pumpAndSettle();
    expect(store.userName, 'Sarita Devi');
  });

  testWidgets('invalid invite never opens confirmation or changes the phone', (
    tester,
  ) async {
    await pumpFamily(tester);
    await tester.tap(find.byKey(const Key('family-setup')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choose-join')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('family-code-input')), '12');
    await tester.tap(find.byKey(const Key('family-join')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-family-join')), findsNothing);
    expect(find.byKey(const Key('family-sync-error')), findsOneWidget);
    expect(store.sync.familyCode, isNull);
    expect(store.medicines, isNotEmpty);
  });

  testWidgets('a wrong code shows an error and a right one joins', (
    tester,
  ) async {
    await pumpFamily(tester);
    // a family that already exists in the cloud (created by another phone)
    final other = FakeSyncService(cloud);
    final code = await other.createFamily({
      'medicines': [],
      'schedule': [],
      'family': [],
      'contacts': [],
    });
    await tester.tap(find.byKey(const Key('family-sync-card')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('choose-join')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('family-code-input')),
      'XXXX-XXXX',
    );
    await tester.tap(find.byKey(const Key('family-join')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-family-join')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('family-sync-error')), findsOneWidget);
    expect(store.sync.familyCode, isNull);

    await tester.enterText(find.byKey(const Key('family-code-input')), code);
    await tester.tap(find.byKey(const Key('family-join')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.sync.familyCode, isNull);
    expect(store.medicines, isNotEmpty);
    await tester.tap(find.byKey(const Key('family-join')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-family-join')));
    await tester.pumpAndSettle();
    expect(store.sync.familyCode, code);
    expect(store.medicines, isEmpty); // replaced by the (empty) family
    expect(find.byKey(const Key('family-sync-error')), findsNothing);
  });
}
