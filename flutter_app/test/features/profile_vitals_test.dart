import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/models/vital.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';

DateTime _clock() => DateTime(2026, 10, 27, 14, 7);

Future<AppStore> _store({Random? random, bool includeDemoData = true}) async {
  SharedPreferences.setMockInitialValues({});
  return AppStore(
    await SharedPreferences.getInstance(),
    clock: _clock,
    random: random,
  )..load(includeDemoData: includeDemoData);
}

void main() {
  group('AppStore vitals and simulated wearable', () {
    test(
      'addVital inserts newest first, calculates the status and persists',
      () async {
        final store = await _store();
        var notified = 0;
        store.addListener(() => notified++);
        store.addVital(
          type: VitalType.heartRate,
          value: 130,
          notes: 'after stairs',
        );
        expect(store.vitals, hasLength(16));
        expect(store.latestVital(VitalType.heartRate)!.value, 130);
        expect(store.latestVital(VitalType.heartRate)!.status, 'Elevated');
        expect(store.latestVital(VitalType.heartRate)!.notes, 'after stairs');
        expect(notified, 1);

        final prefs = await SharedPreferences.getInstance();
        final reloaded = AppStore(prefs, clock: _clock)..load();
        expect(reloaded.vitals, hasLength(16));
        expect(reloaded.latestVital(VitalType.heartRate)!.value, 130);
      },
    );

    test('addVital for blood pressure keeps the diastolic number', () async {
      final store = await _store();
      store.addVital(type: VitalType.bloodPressure, value: 135, secondary: 85);
      final r = store.latestVital(VitalType.bloodPressure)!;
      expect(r.displayValue, '135/85');
      expect(r.status, 'High');
    });

    test(
      'vitalsHistory returns the newest 7 of a type, oldest first',
      () async {
        final store = await _store();
        expect(store.vitalsHistory(VitalType.heartRate).map((r) => r.value), [
          72,
          78,
          70,
          75,
          72,
        ]);
        for (final v in <double>[80, 81, 82, 83]) {
          store.addVital(type: VitalType.heartRate, value: v);
        }
        final h = store.vitalsHistory(VitalType.heartRate);
        expect(h, hasLength(7));
        expect(h.last.value, 83); // newest at the end
        expect(h.map((r) => r.value), [70, 75, 72, 80, 81, 82, 83]);
        expect(
          store
              .vitalsHistory(VitalType.heartRate, limit: 2)
              .map((r) => r.value),
          [82, 83],
        );
      },
    );

    test(
      'simulated sync only moves the demo numbers and never writes vitals',
      () async {
        final store = await _store(random: Random(7));
        final before = store.vitals.length;
        final steps = store.connectedWristband.dailySteps;
        store.syncWristbandTelemetryNow();
        expect(store.isWristbandSyncing, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(
          store.isWristbandSyncing,
          isTrue,
        ); // still waiting (0.9 s in Swift)
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(store.isWristbandSyncing, isFalse);
        final w = store.connectedWristband;
        expect(w.liveHeartRate, inInclusiveRange(72, 76));
        expect(w.dailySteps - steps, inInclusiveRange(40, 120));
        expect(w.liveSpO2, inInclusiveRange(98.0, 99.0));
        expect(store.vitals, hasLength(before));
      },
    );

    test('connecting another device swaps it with the current one', () async {
      final store = await _store();
      final other = store.availableWristbands[1]; // MediBand Pro X1
      store.connectWristband(other);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(store.connectedWristband.name, 'MediBand Pro X1');
      expect(store.connectedWristband.isConnected, isTrue);
      expect(store.connectedWristband.isAppleWatch, isFalse);
      expect(store.availableWristbands.first.name, 'Apple Watch Series 10');
      expect(store.availableWristbands.first.isConnected, isFalse);
      expect(store.availableWristbands, hasLength(4));
      expect(store.availableWristbands.any((d) => d.id == other.id), isFalse);
    });

    test('disconnect keeps the device but marks it disconnected', () async {
      final store = await _store();
      store.disconnectWristband();
      expect(store.connectedWristband.isConnected, isFalse);
      expect(store.connectedWristband.name, 'Apple Watch Series 10');
    });
  });

  group('Profile screen', () {
    late AppStore store;

    Future<void> pumpApp(
      WidgetTester tester, {
      int tab = 6,
      Random? random,
      bool includeDemoData = true,
    }) async {
      store = await _store(random: random, includeDemoData: includeDemoData);
      final launch = LaunchOptions(noSplash: true, tab: tab);
      launch.applyTo(store);
      tester.view.physicalSize = const Size(390 * 3, 2800 * 3);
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

    Future<void> tapKey(WidgetTester tester, String key) async {
      final f = find.byKey(Key(key));
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('header shows the real onboarding values, nothing invented', (
      tester,
    ) async {
      await pumpApp(tester);
      // Before onboarding: no email, phone or blood group are made up.
      expect(find.text('ayush@mediroutine.com'), findsNothing);
      expect(find.textContaining('Blood:'), findsNothing);
      expect(find.text('General'), findsOneWidget);
      store.completeOnboarding(
        name: 'Sarita',
        age: 52,
        email: 'sarita@example.com',
        phone: '+91 98765 01234',
        bloodGroup: 'B+',
        conditions: const ['Diabetes'],
      );
      await tester.pumpAndSettle();
      expect(find.text('Sarita'), findsOneWidget);
      expect(find.text('sarita@example.com'), findsOneWidget);
      expect(find.text('+91 98765 01234'), findsOneWidget);
      expect(find.text('Blood: B+'), findsOneWidget);
      expect(find.text('Age 52 • Diabetes'), findsOneWidget);
    });

    testWidgets('demo vitals give way to four empty cards and no chart', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.text('Ayush'), findsOneWidget);
      expect(find.text('Apple Watch Synced (demo)'), findsOneWidget);
      expect(find.text('Health Telemetry'), findsOneWidget);
      expect(find.text('Account & Care'), findsOneWidget);
      expect(find.text('Biometric Telemetry'), findsOneWidget);
      expect(find.text('Vitals you have logged'), findsOneWidget);
      for (final t in ['72', '118/76', '92', '36.6']) {
        expect(find.text(t), findsNothing);
      }
      for (final t in [
        'Heart Rate',
        'Blood Pressure',
        'Blood Sugar',
        'Temperature',
      ]) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('No reading'), findsNWidgets(4));
      expect(find.text('No readings logged yet.'), findsOneWidget);
      expect(find.byKey(const Key('profile-chart-average')), findsNothing);
      expect(find.byKey(const Key('profile-chart')), findsNothing);
      expect(find.text('Normal'), findsNothing);
    });

    testWidgets('chart follows the selected card and shows the average', (
      tester,
    ) async {
      await pumpApp(tester);
      store.addVital(type: VitalType.heartRate, value: 80);
      store.addVital(type: VitalType.heartRate, value: 90);
      store.addVital(type: VitalType.bloodPressure, value: 130, secondary: 85);
      store.addVital(type: VitalType.temperature, value: 37.4);
      await tester.pumpAndSettle();

      expect(find.text('Heart Rate Telemetry'), findsOneWidget);
      expect(find.text('Average: 85 bpm'), findsOneWidget);
      expect(find.text('Last 7 readings'), findsOneWidget);

      await tapKey(tester, 'vital-card-bloodPressure');
      expect(find.text('Blood Pressure Telemetry'), findsOneWidget);
      expect(find.text('Average systolic: 130 mmHg'), findsOneWidget);

      await tapKey(tester, 'vital-card-temperature');
      expect(find.text('Temperature Telemetry'), findsOneWidget);
      expect(find.text('Average: 37.4 °C'), findsOneWidget);

      await tapKey(tester, 'vital-card-bloodSugar');
      expect(find.text('No readings logged yet.'), findsOneWidget);
      expect(find.byKey(const Key('profile-chart-average')), findsNothing);
    });

    testWidgets(
      'Steps, Sleep and Weight tabs show the logged values without invented extras',
      (tester) async {
        await pumpApp(tester);
        for (final tab in ['Steps', 'Sleep', 'Weight']) {
          await tapKey(tester, 'vital-tab-$tab');
          expect(
            find.text('Nothing logged yet. Tap Log to add one.'),
            findsOneWidget,
          );
        }
        store.addVital(type: VitalType.steps, value: 8240);
        store.addVital(type: VitalType.sleep, value: 7.8);
        store.addVital(type: VitalType.weight, value: 68);
        await tester.pumpAndSettle();
        await tapKey(tester, 'vital-tab-Steps');
        expect(find.text('Daily Step Log'), findsOneWidget);
        expect(find.text('8240'), findsOneWidget);
        expect(find.text('82% of goal'), findsOneWidget);
        expect(find.textContaining('6.2 km'), findsNothing);
        expect(find.textContaining('380 kcal'), findsNothing);

        await tapKey(tester, 'vital-tab-Sleep');
        expect(find.text('Sleep Log'), findsOneWidget);
        expect(find.text('7.8 hrs'), findsWidgets);
        expect(find.text('Restful'), findsOneWidget);
        expect(find.textContaining('92% Score'), findsNothing);
        expect(find.textContaining('Deep sleep'), findsNothing);

        await tapKey(tester, 'vital-tab-Weight');
        expect(find.text('Weight Log'), findsOneWidget);
        expect(find.text('68.0 kg'), findsOneWidget);
        expect(
          find.text('--'),
          findsOneWidget,
        ); // one log only: no change to show
        expect(find.textContaining('BMI'), findsNothing);

        await tapKey(tester, 'vital-tab-Vitals');
        expect(find.text('Heart Rate Telemetry'), findsOneWidget);
      },
    );

    testWidgets(
      'Log Vital saves a reading and the card shows it with its status',
      (tester) async {
        await pumpApp(tester);
        await tapKey(tester, 'profile-log');
        expect(find.text('Log Vital'), findsOneWidget);
        expect(find.text('BIOMETRIC CATEGORY'), findsOneWidget);
        expect(find.text('VALUE (BPM)'), findsOneWidget);
        expect(find.text('CLINICAL NOTES / CONTEXT'), findsOneWidget);

        await tester.enterText(find.byKey(const Key('vital-value')), '130');
        await tester.enterText(
          find.byKey(const Key('vital-notes')),
          'after stairs',
        );
        await tapKey(tester, 'vital-save');
        expect(find.text('Log Vital'), findsNothing);
        expect(store.vitals, hasLength(16));
        expect(store.latestVital(VitalType.heartRate)!.notes, 'after stairs');
        expect(find.text('130'), findsOneWidget);
        expect(find.text('Elevated'), findsOneWidget);
      },
    );

    testWidgets('Log Vital for blood pressure asks for both numbers', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapKey(tester, 'profile-log');
      await tapKey(tester, 'vital-type');
      await tester.tap(
        find.widgetWithText(PopupMenuItem<VitalType>, 'Blood Pressure'),
      );
      await tester.pumpAndSettle();
      expect(find.text('VALUE (MMHG)'), findsOneWidget);
      expect(find.byKey(const Key('vital-secondary')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('vital-value')), '135');
      await tester.enterText(find.byKey(const Key('vital-secondary')), '');
      await tapKey(tester, 'vital-save');
      expect(find.byKey(const Key('vital-error')), findsOneWidget);
      expect(find.text('Log Vital'), findsOneWidget);
      expect(store.vitals, hasLength(15));

      await tester.enterText(find.byKey(const Key('vital-secondary')), '85');
      await tapKey(tester, 'vital-save');
      expect(find.text('Log Vital'), findsNothing);
      expect(find.text('135/85'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
    });

    testWidgets(
      'Log Vital rejects empty, non-numeric, negative and infinite values',
      (tester) async {
        await pumpApp(tester);
        await tapKey(tester, 'profile-log');
        for (final bad in ['', 'abc', '-5', 'NaN', 'Infinity']) {
          await tester.enterText(find.byKey(const Key('vital-value')), bad);
          await tapKey(tester, 'vital-save');
          expect(
            find.byKey(const Key('vital-error')),
            findsOneWidget,
            reason: bad,
          );
          expect(store.vitals, hasLength(15), reason: bad);
        }
        await tester.enterText(find.byKey(const Key('vital-value')), '0');
        await tapKey(tester, 'vital-save');
        expect(
          store.vitals,
          hasLength(16),
        ); // zero is a valid number (e.g. 0 steps)
      },
    );

    testWidgets('Cancel closes Log Vital without saving', (tester) async {
      await pumpApp(tester);
      await tapKey(tester, 'profile-log');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Log Vital'), findsNothing);
      expect(store.vitals, hasLength(15));
    });

    testWidgets(
      'Pulse scanner is labelled simulated, shows a demo value and saves nothing',
      (tester) async {
        await pumpApp(tester, random: Random(3));
        await tapKey(tester, 'profile-pulse');
        expect(find.byKey(const Key('pulse-simulated')), findsOneWidget);
        expect(find.textContaining('SIMULATED'), findsOneWidget);
        expect(find.text('Bio-Pulse Radar'), findsOneWidget);
        expect(find.text('STANDBY'), findsOneWidget);
        expect(find.text('Touch & Scan'), findsOneWidget);
        expect(find.text('Start Demo Scan'), findsOneWidget);

        await tester.tap(find.byKey(const Key('pulse-toggle')));
        await tester.pump();
        expect(find.text('SIMULATING'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        final pct = int.parse(
          (tester.widget<Text>(find.byKey(const Key('pulse-percent'))).data!)
              .replaceAll('%', ''),
        );
        expect(
          pct,
          inInclusiveRange(20, 40),
        ); // ~0.3 per second (0.015 per 50 ms)

        await tester.pump(const Duration(seconds: 4));
        expect(find.text('BPM • Demo value'), findsOneWidget);
        final bpm = int.parse(
          tester.widget<Text>(find.byKey(const Key('pulse-bpm'))).data!,
        );
        expect(bpm, inInclusiveRange(71, 77));
        expect(find.textContaining('nothing was saved'), findsOneWidget);
        expect(find.textContaining('Log '), findsNothing);
        expect(find.textContaining('Optimal'), findsNothing);
        expect(find.textContaining('99.4%'), findsNothing);
        expect(store.vitals, hasLength(15));

        await tester.tap(find.byKey(const Key('pulse-again')));
        await tester.pump();
        expect(find.text('Touch & Scan'), findsOneWidget);
        expect(find.text('Start Demo Scan'), findsOneWidget);

        await tester.tap(find.byKey(const Key('pulse-close')));
        await tester.pumpAndSettle();
        expect(find.text('Bio-Pulse Radar'), findsNothing);
        expect(store.vitals, hasLength(15));
      },
    );

    testWidgets(
      'Pulse scanner can be cancelled mid-scan and closed while running',
      (tester) async {
        await pumpApp(tester);
        await tapKey(tester, 'profile-pulse');
        await tester.tap(find.byKey(const Key('pulse-toggle')));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Cancel Demo'), findsOneWidget);
        await tester.tap(find.byKey(const Key('pulse-toggle')));
        await tester.pump();
        expect(find.text('STANDBY'), findsOneWidget);
        expect(find.text('Touch & Scan'), findsOneWidget);

        await tester.tap(find.byKey(const Key('pulse-toggle')));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byKey(const Key('pulse-close')));
        await tester.pumpAndSettle(); // no pending timer left behind
        expect(find.text('Bio-Pulse Radar'), findsNothing);
      },
    );

    testWidgets('Home heartbeat card opens the same simulated scanner', (
      tester,
    ) async {
      await pumpApp(tester, tab: 0);
      await tapKey(tester, 'home-pulse-scan');
      expect(find.text('Bio-Pulse Radar'), findsOneWidget);
      expect(find.byKey(const Key('pulse-simulated')), findsOneWidget);
    });

    testWidgets(
      'Wearable sheet is labelled simulated; sync does not touch vitals',
      (tester) async {
        await pumpApp(tester, random: Random(5));
        await tapKey(tester, 'profile-wristband-chip');
        expect(find.byKey(const Key('wb-simulated')), findsOneWidget);
        expect(find.text('Wearables (demo)'), findsOneWidget);
        expect(find.byKey(const Key('wb-name')), findsOneWidget);
        expect(find.text('Apple Watch Series 10'), findsOneWidget);
        expect(find.text('Demo: Connected'), findsOneWidget);
        expect(find.text('Simulated Wearable Telemetry'), findsOneWidget);
        expect(
          find.text('Simulated'),
          findsNWidgets(3),
        ); // tiles without extra text
        expect(find.textContaining('HealthKit'), findsNothing);
        expect(find.textContaining('Optimal 98%+'), findsNothing);
        expect(find.textContaining('broadcasts emergency SOS'), findsNothing);

        await tester.tap(find.byKey(const Key('wb-sync')));
        await tester.pump();
        expect(store.isWristbandSyncing, isTrue);
        expect(find.text('Simulating...'), findsWidgets);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(store.isWristbandSyncing, isFalse);
        expect(find.text('Simulate Sync'), findsOneWidget);
        expect(store.vitals, hasLength(15));
      },
    );

    testWidgets(
      'Wearable settings toggles, disconnect confirmation and connecting another device',
      (tester) async {
        await pumpApp(tester);
        await tapKey(tester, 'profile-wristband-chip');
        expect(store.connectedWristband.isFallDetectionEnabled, isTrue);
        await tapKey(tester, 'wb-fall');
        expect(store.connectedWristband.isFallDetectionEnabled, isFalse);

        await tapKey(tester, 'wb-disconnect');
        expect(find.text('Disconnect Apple Watch Series 10?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('wb-disconnect-cancel')));
        await tester.pumpAndSettle();
        expect(store.connectedWristband.isConnected, isTrue);

        await tapKey(tester, 'wb-disconnect');
        await tester.tap(find.byKey(const Key('wb-disconnect-confirm')));
        await tester.pumpAndSettle();
        expect(store.connectedWristband.isConnected, isFalse);
        expect(find.text('Disconnected'), findsOneWidget);
        expect(find.text('Connect (demo)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('wb-done')));
        await tester.pumpAndSettle();
        expect(find.text('Apple Watch Paired (demo)'), findsOneWidget);

        await tapKey(tester, 'profile-wristband-chip');
        final other = store.availableWristbands[1];
        await tapKey(tester, 'wb-connect-${other.id}');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('MediBand Pro X1'), findsWidgets);
        expect(store.connectedWristband.name, 'MediBand Pro X1');
      },
    );

    testWidgets(
      'Account & Care: counts, honest subtitles and navigation links',
      (tester) async {
        await pumpApp(tester);
        await tapKey(tester, 'profile-seg-account');
        expect(find.text('Connected Services & Care'), findsOneWidget);
        expect(find.text('4 family members connected'), findsOneWidget);
        expect(
          find.text('0 medical documents saved on this device'),
          findsOneWidget,
        );
        expect(find.text('6 doctors, 1 active bookings'), findsOneWidget);
        expect(find.text('Preferences'), findsOneWidget);
        expect(find.text('Safety & Support'), findsOneWidget);
        expect(find.text('Emergency numbers 112 / 108'), findsOneWidget);
        expect(
          find.text('Privacy policy and deletion requests'),
          findsOneWidget,
        );
        expect(find.textContaining('Secure Enclave'), findsNothing);
        expect(find.textContaining('encrypted'), findsNothing);
        expect(find.textContaining('direct dispatch'), findsNothing);
        expect(find.text('Apple Watch & Smart Wearables'), findsOneWidget);
        expect(
          find.textContaining('Simulated HR 72 BPM & 8420 Steps'),
          findsOneWidget,
        );
        expect(
          find.text('MediRoutine v2.0 • Healthy Today, Happier Tomorrow'),
          findsOneWidget,
        );

        await tapKey(tester, 'profile-privacy');
        expect(find.byKey(const Key('read-privacy-policy')), findsOneWidget);
        expect(
          find.byKey(const Key('request-account-deletion')),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        await tapKey(tester, 'link-doctors');
        expect(store.selectedTab, 2);
      },
    );

    testWidgets('Account links open Family (5) and Vault (3)', (tester) async {
      await pumpApp(tester);
      await tapKey(tester, 'profile-seg-account');
      await tapKey(tester, 'link-family');
      expect(store.selectedTab, 5);
      store.selectedTab = 6;
      await tester.pumpAndSettle();
      await tapKey(tester, 'profile-seg-account');
      await tapKey(tester, 'link-vault');
      expect(store.selectedTab, 3);
    });

    testWidgets('Emergency row opens SOS, Wearable rows open the sheet', (
      tester,
    ) async {
      await pumpApp(tester);
      await tapKey(tester, 'profile-seg-account');
      await tapKey(tester, 'profile-sos');
      expect(find.text('Emergency Help'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'profile-wearable-card');
      expect(find.byKey(const Key('wb-simulated')), findsOneWidget);
    });

    testWidgets(
      'Account & Care has no demo reset and keeps saved family records',
      (tester) async {
        await pumpApp(tester, includeDemoData: false);
        store.completeOnboarding(name: 'Sample Person', age: 42);
        store.addMedicine(
          name: 'QA saved medicine',
          dosage: '10 mg',
          form: MedicineForm.tablet,
          quantity: 1,
          timing: MealTiming.afterFood,
          time: _clock(),
          memberName: store.userName,
          memberId: store.thisPhoneProfile!.id,
        );
        final sync = FakeSyncService(FakeCloud());
        await store.attachSync(sync);
        await store.createFamily();
        final writes = sync.pushed;
        final medicineId = store.medicines.single.id;
        final profileId = store.familyMembers.single.id;

        await tester.pumpAndSettle();
        await tapKey(tester, 'profile-seg-account');
        expect(find.byKey(const Key('dev-backend-check')), findsOneWidget);
        expect(find.byKey(const Key('profile-reset')), findsNothing);
        expect(find.text('Reset to Default Demo Data'), findsNothing);
        expect(store.medicines.single.id, medicineId);
        expect(store.familyMembers.single.id, profileId);
        expect(sync.pushed, writes);
      },
    );

    testWidgets('dark mode renders the Profile without errors', (tester) async {
      await pumpApp(tester);
      store.isDarkMode = true;
      await tester.pumpAndSettle();
      expect(find.text('Biometric Telemetry'), findsOneWidget);
      await tapKey(tester, 'profile-seg-account');
      expect(find.text('Preferences'), findsOneWidget);
    });
  });
}
