@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mediroutine/core/api/ai_api.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/voice/voice_assistant_controller.dart';
import 'package:mediroutine/features/voice/voice_assistant_sheet.dart';
import 'package:mediroutine/features/voice/voice_platform.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/core/platform/emergency_location.dart';
import 'package:mediroutine/features/emergency/emergency_sheet.dart';
import 'package:mediroutine/features/schemes/schemes_sheet.dart';
import 'package:mediroutine/features/insurance/insurance_sheet.dart';
import 'package:mediroutine/features/savings/savings_sheet.dart';
import 'package:mediroutine/features/diet/diet_sheet.dart';
import 'package:mediroutine/core/widgets/sheet_scaffold.dart';
import 'package:mediroutine/features/doctors/book_doctor_sheet.dart';
import 'package:mediroutine/features/language/language_sheet.dart';
import 'package:mediroutine/features/notifications/notification_center_sheet.dart';
import 'package:mediroutine/features/notifications/refill_inventory_sheet.dart';
import 'package:mediroutine/features/profile/add_vital_sheet.dart';
import 'package:mediroutine/features/profile/pulse_scanner_sheet.dart';
import 'package:mediroutine/features/profile/wristband_sheet.dart';
import 'package:mediroutine/features/schedule/add_medicine_sheet.dart';
import 'package:mediroutine/features/shell/main_shell.dart';
import 'package:mediroutine/features/vault/vault_sheets.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// High-resolution renders for side-by-side comparison with `migration/screenshots/ios/`.
/// Uses the real bundled fonts (Nunito + Material icons) instead of the test font.
///
/// Regenerate:  flutter test --tags golden --run-skipped --update-goldens test/golden
Future<void> loadAppFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  // The app uses the platform 'monospace' family for times (SF Mono on iOS). The test engine has
  // none, so borrow the local OS monospace font for these renders only (not bundled, not committed).
  for (final path in [
    'C:/Windows/Fonts/consola.ttf',
    '/System/Library/Fonts/SFNSMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      await (FontLoader('monospace')..addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          ))
          .load();
      break;
    }
  }
}

class _GoldenApi extends AiApi {
  _GoldenApi() : super(ApiClient(baseUrl: 'http://fake'));

  @override
  Future<AssistantReply> chat({
    required String question,
    required List<ChatTurn> history,
    required String languageCode,
  }) async => const AssistantReply(
    answer: 'Paracetamol is generally taken with water. Ask your pharmacist if you are unsure about timing with other medicines.',
    category: 'General Health',
    isEmergency: false,
    action: 'Ask your pharmacist',
    languageCode: 'en-IN',
  );
}

class _GoldenRecorder implements VoiceRecorder {
  @override
  Future<bool> start(void Function(Uint8List pcm) onData) async => true;

  @override
  Future<void> stop() async {}
}

class _GoldenSpeaker implements VoiceSpeaker {
  @override
  Future<bool> speak(String t, String l, void Function() d) async => false;

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  late AppStore store;

  setUpAll(loadAppFonts);

  /// The real app widget at iPhone size (390×844 @2x), Tue 27 Oct 2026 14:07 like the iOS screenshots.
  Future<void> pumpApp(WidgetTester tester, LaunchOptions launch) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    launch.applyTo(store);
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediRoutineApp(
        store: store,
        api: ApiClient(baseUrl: 'http://localhost:8000'),
        launch: launch,
      ),
    );
  }

  Future<void> snap(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('renders/$name.png'),
  );

  testWidgets('S3 splash', (tester) async {
    await pumpApp(tester, const LaunchOptions());
    await tester.pump(
      const Duration(milliseconds: 1000),
    ); // intro animations done; rings keep pulsing
    await snap('s3_splash');
  });

  testWidgets('S4 Home (compare 01_home.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    await snap('s4_home');
  });

  testWidgets('S4 Home dark', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, dark: true));
    await tester.pumpAndSettle();
    await snap('s4_home_dark');
  });

  testWidgets('S5 Notification Center (compare 09_notification_center.jpg)', (
    tester,
  ) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showNotificationCenter(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s5_notification_center');
  });

  testWidgets('S5 Refill Stock sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showIosSheet(
      tester.element(find.byType(MainShell)),
      (_) => const RefillInventorySheet(),
    );
    await tester.pumpAndSettle();
    await snap('s5_refill_stock');
  });

  testWidgets('S1 Schedule in the shell (compare 04_schedule.jpg)', (
    tester,
  ) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 1));
    await tester.pumpAndSettle();
    await snap('s1_schedule');
  });

  testWidgets('S3 Schedule dark', (tester) async {
    await pumpApp(
      tester,
      const LaunchOptions(noSplash: true, tab: 1, dark: true),
    );
    await tester.pumpAndSettle();
    await snap('s3_schedule_dark');
  });

  testWidgets('S2 Add Medicine (compare 10_add_medicine.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 1));
    await tester.pumpAndSettle();
    showAddMedicineSheet(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s2_add_medicine');
  });

  testWidgets('S3 Add Medicine dark', (tester) async {
    await pumpApp(
      tester,
      const LaunchOptions(noSplash: true, tab: 1, dark: true),
    );
    await tester.pumpAndSettle();
    showAddMedicineSheet(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s3_add_medicine_dark');
  });

  testWidgets('S3 Language sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 1));
    await tester.pumpAndSettle();
    showLanguageSheet(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s3_language');
  });

  testWidgets('S6 Doctors (compare 05_doctors.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 2));
    await tester.pumpAndSettle();
    await snap('s6_doctors');
  });

  testWidgets('S6 Doctors dark', (tester) async {
    await pumpApp(
      tester,
      const LaunchOptions(noSplash: true, tab: 2, dark: true),
    );
    await tester.pumpAndSettle();
    await snap('s6_doctors_dark');
  });

  testWidgets('S6 Book Doctor sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 2));
    await tester.pumpAndSettle();
    showBookDoctorSheet(
      tester.element(find.byType(MainShell)),
      store.doctors.first,
    );
    await tester.pumpAndSettle();
    await snap('s6_book_doctor');
  });

  testWidgets('S6 Vault (compare 15_vault.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 3));
    await tester.pumpAndSettle();
    await snap('s6_vault');
  });

  testWidgets('S6 Vault dark', (tester) async {
    await pumpApp(
      tester,
      const LaunchOptions(noSplash: true, tab: 3, dark: true),
    );
    await tester.pumpAndSettle();
    await snap('s6_vault_dark');
  });

  testWidgets('S6 Medical History Beam sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 3));
    await tester.pumpAndSettle();
    final beam = find.byKey(const Key('vault-transfer'));
    await tester.ensureVisible(beam);
    await tester.tap(beam);
    await tester.pumpAndSettle();
    await snap('s6_doctor_transition');
  });

  testWidgets('S6 Add Record sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 3));
    await tester.pumpAndSettle();
    showAddRecordSheet(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s6_add_record');
  });

  testWidgets('S7 Profile telemetry (compare 06_profile_telemetry.jpg)', (
    tester,
  ) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 6));
    await tester.pumpAndSettle();
    await snap('s7_profile_telemetry');
  });

  testWidgets('S7 Profile telemetry dark', (tester) async {
    await pumpApp(
      tester,
      const LaunchOptions(noSplash: true, tab: 6, dark: true),
    );
    await tester.pumpAndSettle();
    await snap('s7_profile_telemetry_dark');
  });

  testWidgets('S7 Profile account (compare 07_profile_account.jpg)', (
    tester,
  ) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 6));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-seg-account')));
    await tester.pumpAndSettle();
    await snap('s7_profile_account');
  });

  testWidgets('S7 Log Vital sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 6));
    await tester.pumpAndSettle();
    showAddVitalSheet(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s7_log_vital');
  });

  testWidgets('S7 Simulated pulse scanner', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 6));
    await tester.pumpAndSettle();
    showPulseScanner(tester.element(find.byType(MainShell)), random: Random(1));
    await tester.pumpAndSettle();
    await snap('s7_pulse_scanner');
    await tester.tap(find.byKey(const Key('pulse-toggle')));
    await tester.pump(const Duration(seconds: 5));
    await snap('s7_pulse_scanner_result');
  });

  testWidgets('S10 schemes (compare 14_govt_schemes.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showGovtSchemes(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s10_schemes');
    await tester.tap(find.byKey(const Key('scheme-hero')));
    await tester.pumpAndSettle();
    await snap('s10_scheme_detail');
  });
  testWidgets('S10 insurance (compare 16_insurance.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showInsuranceVault(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s10_insurance');
    await tester.tap(find.text('Show Digital e-Card'));
    await tester.pumpAndSettle();
    await snap('s10_ecard');
  });
  testWidgets('S10 add policy', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showIosSheet(
      tester.element(find.byType(MainShell)),
      (_) => const AddPolicySheet(),
    );
    await tester.pumpAndSettle();
    await snap('s10_add_policy');
  });
  testWidgets('S10 family medicine access', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showMedicineSavings(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s10_savings');
  });
  testWidgets('S10 diet (compare 18_diet.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showDietPlan(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s10_diet');
    await tester.tap(find.byKey(const Key('diet-tab-1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('SOURCE MEAL EXAMPLES (medical review)'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(DietPlanSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await snap('s10_diet_meals');
  });
  testWidgets('S10 insurance dark', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, dark: true));
    await tester.pumpAndSettle();
    showInsuranceVault(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s10_insurance_dark');
  });

  testWidgets('S9 Emergency Help (compare 08_sos.jpg)', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    showIosSheet(
      tester.element(find.byType(MainShell)),
      (_) => EmergencySheet(
        locate: () async => const EmergencyLocation(LocationState.unavailable),
        launcher: (_) async => false,
      ),
    );
    await tester.pumpAndSettle();
    await snap('s9_sos');
    await tester.tap(find.byKey(const Key('sos-start')));
    await tester.pump();
    await snap('s9_countdown');
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Medical Info'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(EmergencySheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Medical Info'));
    await tester.pumpAndSettle();
    await snap('s9_medical_info');
  });

  testWidgets('S8 Family screens', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 5));
    await tester.pumpAndSettle();
    await snap('s8_family');
    await tester.tap(find.byKey(const Key('family-setup')));
    await tester.pumpAndSettle();
    await snap('s8_family_setup');
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await snap('s8_add_member');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(store.familyMembers.first.displayNameWithRelation),
    );
    await tester.pumpAndSettle();
    await snap('s8_member_profile');
  });

  testWidgets('S7 Simulated wearable sheet', (tester) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true, tab: 6));
    await tester.pumpAndSettle();
    showWristbandSheet(tester.element(find.byType(MainShell)));
    await tester.pumpAndSettle();
    await snap('s7_wearable');
  });

  testWidgets('S11 Voice assistant (compare 19_voice_assistant.jpg)', (
    tester,
  ) async {
    await pumpApp(tester, const LaunchOptions(noSplash: true));
    await tester.pumpAndSettle();
    final c = VoiceAssistantController(
      api: _GoldenApi(),
      recorder: _GoldenRecorder(),
      speaker: _GoldenSpeaker(),
      language: store.currentLanguage,
      onInteraction: store.addVoiceInteraction,
    );
    addTearDown(c.dispose);
    showVoiceAssistant(tester.element(find.byType(MainShell)), controller: c);
    await tester.pumpAndSettle();
    await snap('s11_voice');
    await tester.enterText(
      find.byKey(const Key('voice-input')),
      'Can I take paracetamol after food?',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('voice-send')));
    await tester.pumpAndSettle();
    await snap('s11_voice_answer');
    await tester.tap(find.byKey(const Key('voice-mic')));
    await tester.pump();
    await tester.pump();
    await snap('s11_voice_listening');
  });
}
