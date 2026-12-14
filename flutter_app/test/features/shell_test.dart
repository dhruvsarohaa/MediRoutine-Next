import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/core/i18n/language_manager.dart';
import 'package:mediroutine/features/language/language_sheet.dart';
import 'package:mediroutine/features/schedule/schedule_screen.dart';
import 'package:mediroutine/features/shell/main_shell.dart';
import 'package:mediroutine/features/shell/splash_screen.dart';
import 'package:mediroutine/features/onboarding/onboarding_screen.dart';
import 'package:mediroutine/features/voice/voice_assistant_sheet.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/app_language.dart';
import 'package:mediroutine/models/voice_interaction.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppStore store;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final language in AppLanguage.values) {
      await const AppCopyDelegate().load(
        Locale(language.code.split('-').first),
      );
    }
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    LaunchOptions launch = const LaunchOptions(noSplash: true),
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    launch.applyTo(store);
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediRoutineApp(
        store: store,
        api: ApiClient(baseUrl: 'http://localhost:8000'),
        launch: launch,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('SOS launch option opens emergency sheet once', (tester) async {
    await pumpApp(
      tester,
      launch: const LaunchOptions(noSplash: true, sos: true),
    );
    expect(find.text('Emergency Help'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Emergency Help'), findsNothing);
  });

  testWidgets(
    'splash shows the taglines, then the shell after 1.8 s (+0.5 s fade)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      store = AppStore(await SharedPreferences.getInstance())..load();
      await tester.pumpWidget(
        MediRoutineApp(
          store: store,
          api: ApiClient(baseUrl: 'http://x'),
        ),
      );
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.text('Smart Reminders'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1700));
      expect(find.byType(MainShell), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 600));
      // A new phone: onboarding first, then the app.
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      await tester.enterText(
        find.byKey(const Key('onboarding-name')),
        'Sarita',
      );
      await tester.enterText(find.byKey(const Key('onboarding-age')), '52');
      await tester.enterText(
        find.byKey(const Key('onboarding-email')),
        'sarita@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('onboarding-phone')),
        '9876501234',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('onboarding-continue')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('onboarding-continue')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(MainShell), findsOneWidget);
      expect(store.userName, 'Sarita');
      expect(store.onboarded, isTrue);
    },
  );

  testWidgets(
    'dock switches tabs; Profile button selects tab 6 (MainTabView.swift:158-164)',
    (tester) async {
      await pumpApp(tester);
      expect(store.selectedTab, 0);
      expect(find.text('Home'), findsWidgets);

      await tester.tap(find.byKey(const Key('dock-Schedule')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 1);
      expect(find.byType(ScheduleScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('dock-Doctors')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 2);
      expect(find.text('Doctor Consultations'), findsOneWidget);

      await tester.tap(find.byKey(const Key('dock-Profile')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 6);
      expect(find.text('Biometric Telemetry'), findsOneWidget);
    },
  );

  testWidgets('Dark Mode toggle switches the theme and persists', (
    tester,
  ) async {
    await pumpApp(tester, launch: const LaunchOptions(noSplash: true, tab: 6));
    BuildContext ctx() => tester.element(find.byType(MainShell));
    expect(Theme.of(ctx()).brightness, Brightness.light);

    await tester.tap(find.byKey(const Key('profile-seg-account')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('pref-dark-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pref-dark-mode')));
    await tester.pumpAndSettle();
    expect(store.isDarkMode, isTrue);
    expect(Theme.of(ctx()).brightness, Brightness.dark);
  });

  testWidgets('language change translates the Schedule (tr)', (tester) async {
    await pumpApp(tester, launch: const LaunchOptions(noSplash: true, tab: 1));
    expect(find.text('Medicine Schedule'), findsOneWidget);
    store.currentLanguage = AppLanguage.hindi;
    await tester.pumpAndSettle();
    expect(find.text('दवाओं का शेड्यूल'), findsOneWidget);
    expect(find.text('कभी कोई खुराक न भूलें'), findsOneWidget);
    expect(find.text('+ दवा जोड़ें'), findsOneWidget);
  });

  testWidgets(
    'Hindi Home and Schedule display a localized name with its original strength',
    (tester) async {
      await pumpApp(tester);
      store.currentLanguage = AppLanguage.hindi;
      await tester.pumpAndSettle();
      expect(find.text('पैरासिटामोल 500 mg'), findsWidgets);
      expect(find.textContaining('Expires in'), findsNothing);
      store.selectedTab = 1;
      await tester.pumpAndSettle();
      expect(find.text('पैरासिटामोल 500 mg'), findsWidgets);
      expect(store.todaySchedule.first.medicineName, 'Paracetamol 500 mg');
    },
  );

  testWidgets('all six tabs render in every selectable app language', (
    tester,
  ) async {
    await pumpApp(tester);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    final failures = <String>{};
    final handler = FlutterError.onError;
    FlutterError.onError = (details) {
      final location = details.informationCollector?.call().firstOrNull;
      failures.add(
        '${store.currentLanguage.code} tab ${store.selectedTab}: ${details.exceptionAsString()} $location',
      );
    };
    try {
      for (final language in AppLanguage.values) {
        store.currentLanguage = language;
        for (final tab in [0, 1, 2, 3, 4, 5]) {
          store.selectedTab = tab;
          await tester.pumpAndSettle();
          final ctx = tester.element(find.byType(MainShell));
          expect(Localizations.of<AppLanguage>(ctx, AppLanguage), language);
          expect(
            tester.takeException(),
            isNull,
            reason: '${language.code} tab $tab',
          );
        }
      }
    } finally {
      FlutterError.onError = handler;
    }
    expect(failures, isEmpty);
  });

  testWidgets('launch options: DARK + TAB like -dark -tab 1', (tester) async {
    await pumpApp(
      tester,
      launch: const LaunchOptions(noSplash: true, dark: true, tab: 1),
    );
    expect(store.isDarkMode, isTrue);
    expect(find.byType(ScheduleScreen), findsOneWidget);
  });

  testWidgets('Ask Voice follows all selectable languages', (tester) async {
    await pumpApp(tester);
    final sample = store.voiceInteractions.first;
    final saved = VoiceHealthInteraction(
      userQuestion: 'My original question',
      spokenAnswer: 'My original answer',
      category: 'General Health',
    );
    store.addVoiceInteraction(saved);
    final shortcut = find.byKey(const Key('home-ask-voice'));
    for (final language in AppLanguage.values) {
      store.currentLanguage = language;
      await tester.pumpAndSettle();
      String copy(String text) => LanguageManager.translate(text, language);

      for (final label in ['Ask Voice', 'AI Health Chat']) {
        final translated = copy(label);
        expect(
          find.descendant(of: shortcut, matching: find.text(translated)),
          findsOneWidget,
        );
        if (language != AppLanguage.english) expect(translated, isNot(label));
      }

      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(VoiceAssistantSheet),
          matching: find.text(copy('Ask by Voice')),
        ),
        findsOneWidget,
      );
      final composer = tester.widget<TextField>(
        find.byKey(const Key('voice-input')),
      );
      expect(composer.decoration!.hintText, copy('Message'));
      expect(find.byTooltip(copy('Ask by Voice')), findsOneWidget);
      final sampleBubble = find.byKey(Key('voice-bubble-${sample.id}'));
      for (final label in [sample.userQuestion, sample.spokenAnswer]) {
        final translated = copy(label);
        expect(
          find.descendant(of: sampleBubble, matching: find.text(translated)),
          findsOneWidget,
        );
        if (language != AppLanguage.english) expect(translated, isNot(label));
      }
      expect(find.text(saved.userQuestion), findsOneWidget);
      expect(find.text(saved.spokenAnswer), findsOneWidget);
      await tester.tap(find.byKey(const Key('voice-close')));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Language sheet selects a language and shows codes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance())..load();
    tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: const MaterialApp(home: Scaffold(body: LanguageSheet())),
      ),
    );
    expect(find.text('Select Language'), findsOneWidget);
    expect(find.text('Code: ta-IN'), findsOneWidget);
    await tester.tap(find.byKey(const Key('lang-tamil')));
    await tester.pump();
    expect(store.currentLanguage, AppLanguage.tamil);
  });
}
