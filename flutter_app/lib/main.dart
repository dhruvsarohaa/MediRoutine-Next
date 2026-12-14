import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api/api_client.dart';
import 'core/config/app_config.dart';
import 'core/config/launch_options.dart';
import 'core/i18n/ui_text.dart';
import 'models/app_language.dart';
import 'core/platform/reminder_alert.dart';
import 'core/platform/reminders.dart';
import 'core/platform/reminders_android.dart';
import 'core/platform/reminders_web.dart';
import 'core/sync/firestore_sync_service.dart';
import 'core/sync/sync_service.dart';
import 'core/theme/app_theme.dart';
import 'features/notifications/in_tab_reminder_prompt.dart';
import 'features/schedule/add_medicine_sheet.dart';
import 'features/emergency/emergency_sheet.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/shell/main_shell.dart';
import 'features/shell/splash_screen.dart';
import 'store/app_store.dart';

final GlobalKey<NavigatorState> _appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const launch = LaunchOptions.fromEnvironment();
  final store = AppStore(await SharedPreferences.getInstance())..load();
  launch.applyTo(store);
  await const AppCopyDelegate().load(
    Locale(store.currentLanguage.code.split('-').first),
  );
  final ReminderService reminders = kIsWeb
      ? InTabReminderService()
      : defaultTargetPlatform == TargetPlatform.android
      ? AndroidReminderService()
      : NoopReminderService();
  await store.attachReminders(
    reminders,
    onDue: (due) {
      final foreground =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (foreground) {
        unawaited(
          playReminderAlert(
            due.medicineName,
            store.currentLanguage,
            // Android's notification channel provides the sound, including for
            // scheduled reminders; do not add a second in-app chime here.
            playChime:
                kIsWeb || defaultTargetPlatform != TargetPlatform.android,
          ),
        );
      }
      if (kIsWeb) {
        final context = _appNavigatorKey.currentContext;
        if (context != null) {
          unawaited(showInTabReminderPrompt(context, due, date: store.now));
        }
      }
    },
  );
  final api = ApiClient(baseUrl: AppConfig.apiBaseUrl);
  await _attachFamilySync(store, api);
  // After sync is attached, so the sample family is also deleted from the family's cloud copy.
  store.removeDemoFamilyOnce();
  runApp(
    MediRoutineApp(
      store: store,
      api: api,
      launch: launch,
      navigatorKey: _appNavigatorKey,
    ),
  );
}

/// Family sync runs on Firebase, configured for Android only. Anywhere else (web) or when Firebase
/// cannot start, the app works as before and the Family Sync sheet says it is unavailable.
Future<void> _attachFamilySync(AppStore store, ApiClient api) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await Firebase.initializeApp();
    final auth = FirebaseAuth.instance;
    api.authUserId = () => auth.currentUser?.uid;
    Future<UserCredential>? signingIn;
    api.authToken = () async {
      var user = auth.currentUser;
      if (user == null && AppConfig.backendNext) {
        // A fresh test installation has no saved family and therefore no session yet.
        try {
          signingIn ??= auth.signInAnonymously();
          user = (await signingIn!).user;
        } finally {
          signingIn = null;
        }
      }
      return user?.getIdToken();
    };
    final SyncService sync = FirestoreSyncService(
      await SharedPreferences.getInstance(),
    );
    await store.attachSync(sync);
    if (!AppConfig.useFamilyBackend) return;

    void useBackend() {
      api.baseUrl = sync.backendUrl ?? AppConfig.apiBaseUrl;
    }

    sync.addListener(useBackend);
    useBackend();
  } on Object catch (e) {
    if (kDebugMode) debugPrint('Family sync unavailable: $e');
  }
}

/// `MediRoutineApp` (MediRoutineApp.swift): splash, then `MainTabView`; colour scheme forced by
/// `store.isDarkMode` (`.preferredColorScheme`, :19).
class MediRoutineApp extends StatefulWidget {
  const MediRoutineApp({
    super.key,
    required this.store,
    required this.api,
    this.launch = const LaunchOptions(),
    this.navigatorKey,
  });

  final AppStore store;

  /// Backend client; used by the backend-check screen and, later, the AI slice (S11).
  final ApiClient api;
  final LaunchOptions launch;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<MediRoutineApp> createState() => _MediRoutineAppState();
}

class _MediRoutineAppState extends State<MediRoutineApp> {
  late final AppLifecycleListener _lifecycle;
  late bool _splashFinished =
      widget.launch.noSplash; // -noSplash (MediRoutineApp.swift:6)
  late final _navigatorKey = widget.navigatorKey ?? GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // Day-rollover fix (Q5 b): also check when the app comes back to the foreground.
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  void _onResume() {
    widget.store.checkDayRollover(notify: false);
    unawaited(widget.store.refreshReminders());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _finishSplash() {
    setState(() => _splashFinished = true);
  }

  /// Launch sheets: SOS takes priority over Add Medicine when both flags are set.
  bool _launchHandled = false;

  void _openLaunchSheets() {
    if (_launchHandled || !_splashFinished) return;
    _launchHandled = true;
    if (!widget.launch.addMedicine && !widget.launch.sos) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _navigatorKey.currentState?.overlay?.context;
      if (ctx != null) {
        if (widget.launch.sos) {
          showEmergencyHelp(ctx);
        } else {
          showAddMedicineSheet(ctx);
        }
      }
    });
  }

  static ThemeData _theme(Brightness brightness) {
    final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.primaryRed,
          brightness: brightness,
        ).copyWith(
          primary: p.accent,
          onPrimary: p.isDark ? AppColors.screenBackgroundDark : Colors.white,
          primaryContainer: p.accentSurface,
          onPrimaryContainer: p.accent,
          surface: p.card,
          onSurface: p.text,
          onSurfaceVariant: p.secondary,
          outlineVariant: p.line,
        );
    return ThemeData(
      brightness: brightness,
      fontFamily: AppFonts.rounded,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.screen,
      dividerColor: p.line,
      appBarTheme: AppBarTheme(
        backgroundColor: p.screen,
        foregroundColor: p.text,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: AppFonts.rounded,
          color: p.text,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.field,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.line),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppStore>.value(value: widget.store),
        Provider<ApiClient>.value(value: widget.api),
      ],
      child: Selector<AppStore, (bool, AppLanguage)>(
        selector: (_, s) => (s.isDarkMode, s.currentLanguage),
        builder: (context, settings, _) => MaterialApp(
          locale: Locale(settings.$2.code.split('-').first, 'IN'),
          supportedLocales: [
            for (final language in AppLanguage.values)
              Locale(language.code.split('-').first, 'IN'),
          ],
          localizationsDelegates: const [
            AppCopyDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          navigatorKey: _navigatorKey,
          title: 'MediRoutine',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: settings.$1 ? ThemeMode.dark : ThemeMode.light,
          home: Builder(
            builder: (context) {
              _openLaunchSheets();
              return AnimatedSwitcher(
                duration: const Duration(
                  milliseconds: 500,
                ), // .easeInOut(duration: 0.5) (SplashScreenView:88)
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.98, end: 1.0).animate(anim),
                    child: child,
                  ),
                ),
                child: !_splashFinished
                    ? SplashScreen(
                        key: const ValueKey('splash'),
                        onFinished: _finishSplash,
                      )
                    // First launch on this phone: who uses it. (Developer/test launches with -noSplash
                    // go straight to the app.)
                    : !widget.store.onboarded && !widget.launch.noSplash
                    ? OnboardingScreen(
                        key: const ValueKey('onboarding'),
                        onDone: () => setState(() {}),
                      )
                    : const MainShell(key: ValueKey('main')),
              );
            },
          ),
        ),
      ),
    );
  }
}
