import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/core/theme/ecg_heartbeat.dart';
import 'package:mediroutine/core/theme/motion.dart';
import 'package:mediroutine/features/diet/diet_sheet.dart';
import 'package:mediroutine/features/home/home_screen.dart';
import 'package:mediroutine/features/language/language_sheet.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppStore store;

  Future<void> pumpHome(
    WidgetTester tester, {
    DateTime Function()? clock,
    bool includeDemoData = true,
    bool settle = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: clock ?? () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: includeDemoData);
    if (!includeDemoData) {
      store.completeOnboarding(name: 'New Tester', age: 42);
    }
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
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('the red card sweeps behind fixed, tappable content', (
    tester,
  ) async {
    final previousMotion = Motion.enabled;
    Motion.enabled = true;
    addTearDown(() => Motion.enabled = previousMotion);
    await pumpHome(tester, settle: false);
    final sweep = find.byKey(const Key('home-next-sweep'));
    final card = find.byKey(const Key('home-next-card'));
    final take = find.byKey(const Key('home-take-now'));
    expect(tester.getRect(sweep), tester.getRect(card));
    final buttonRect = tester.getRect(take);

    Future<int?> centerAlpha() => tester.runAsync(() async {
      final size = tester.getSize(sweep);
      final width = size.width.ceil();
      final height = size.height.ceil();
      final recording = ui.PictureRecorder();
      final painter = tester.widget<CustomPaint>(sweep).painter!;
      painter.paint(ui.Canvas(recording), size);
      final picture = recording.endRecording();
      final image = await picture.toImage(width, height);
      final pixels = (await image.toByteData())!;
      final alpha = pixels.getUint8(
        ((height ~/ 2) * width + width ~/ 2) * 4 + 3,
      );
      image.dispose();
      picture.dispose();
      return alpha;
    });

    expect(await centerAlpha(), 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 575));
    expect(await centerAlpha(), greaterThan(180));
    expect(tester.getRect(take), buttonRect);
    expect(take.hitTestable(), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    Motion.enabled = false;
    await pumpHome(tester);
    expect(sweep, findsNothing);
    expect(tester.getRect(take), buttonRect);
  });

  testWidgets('new profile shows empty Home, Schedule and emergency contacts', (
    tester,
  ) async {
    await pumpHome(tester, includeDemoData: false);
    expect(find.text('New Tester'), findsOneWidget);
    expect(find.text('No medicines for you today'), findsOneWidget);
    expect(find.text('No medications match this filter.'), findsNothing);
    expect(find.text('No reading'), findsOneWidget);
    expect(find.byType(EcgHeartbeat), findsNothing);
    expect(find.byKey(const Key('home-bell-badge')), findsNothing);

    await tester.tap(find.byKey(const Key('dock-Schedule')));
    await tester.pumpAndSettle();
    expect(find.text('No scheduled medicines yet.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock-Home')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-sos')));
    await tester.pumpAndSettle();
    expect(find.text('No emergency contacts saved.'), findsOneWidget);
  });

  testWidgets(
    'header, strip, hero and tiles show the seeded state (01_home.jpg)',
    (tester) async {
      await pumpHome(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Good Afternoon,'), findsOneWidget);
      expect(find.text('Ayush'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const Key('home-bell-badge')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      expect(find.text('72'), findsNothing);
      expect(find.text('No reading'), findsOneWidget);
      expect(find.text('Heart Rate'), findsOneWidget);
      // First medicine that is low or expiring: Paracetamol (expires in 7 days)
      expect(find.text('Paracetamol: Expires in 7 days!'), findsOneWidget);
      expect(find.byKey(const Key('home-next-card')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('home-next-card')),
          matching: find.text('Vitamin D3 1000 IU'),
        ),
        findsOneWidget,
      );
      expect(find.text('Next Medicine'), findsOneWidget);
      // The countdown and dose action stay in place.
      expect(find.byKey(const Key('home-countdown-ring')), findsOneWidget);
      expect(find.text('• Ayush'), findsOneWidget);
      for (final t in [
        'Govt Schemes',
        'Ayushman & More',
        'Med Vault',
        '0 Records',
        'Family Sync',
        '4 profiles',
        'Insurance',
        '0 Policies',
        'Save on Meds',
        'Nearby pharmacies',
        'Diet Plan',
        'Meal examples',
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('1 of 3 completed'), findsOneWidget);
      expect(find.text('All (3)'), findsOneWidget);
      expect(find.text('Pending (2)'), findsOneWidget);
      expect(find.text('Taken (1)'), findsOneWidget);
      expect(find.text('Ask Voice'), findsOneWidget);
    },
  );

  testWidgets('Home updates the greeting at noon without a store edit', (
    tester,
  ) async {
    var time = DateTime(2026, 12, 6, 11, 59);
    await pumpHome(tester, clock: () => time);
    expect(find.text('Good Morning,'), findsOneWidget);
    time = DateTime(2026, 12, 6, 12);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Good Afternoon,'), findsOneWidget);
  });

  testWidgets('Ask Voice keeps its dock gap through a drag and inset changes', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final family = FontLoader('Nunito');
      for (final weight in [400, 500, 600, 700, 800, 900]) {
        family.addFont(
          rootBundle.load('assets/fonts/nunito/Nunito-$weight.ttf'),
        );
      }
      await family.load();
      await (FontLoader(
        'monospace',
      )..addFont(rootBundle.load('assets/fonts/nunito/Nunito-600.ttf'))).load();
    });
    await pumpHome(tester);
    tester.view.physicalSize = const Size(1080, 2392);
    tester.view.padding = const FakeViewPadding(top: 100, bottom: 61);
    tester.view.viewPadding = const FakeViewPadding(top: 100, bottom: 61);
    for (final medicine in store.medicines) {
      medicine.stockCount = 100;
      medicine.expiryDate = store.now.add(const Duration(days: 180));
    }
    await tester.pumpAndSettle();

    final scroll = find.byType(SingleChildScrollView).first;
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final voice = find.byKey(const Key('home-ask-voice'));
    final scan = find.byKey(const Key('dock-scan'));
    final profile = find.byKey(const Key('dock-Profile'));
    final next = find.byKey(const Key('home-next-card'));
    final last = store.myDoses.last;
    final row = find.byKey(ValueKey('home-${last.id}'));
    final atRest = tester.getRect(voice);
    final viewport = tester.getRect(scroll);
    final profileGap = tester.getRect(profile).top - atRest.bottom;
    final label = find.descendant(of: voice, matching: find.text('Ask Voice'));
    expect(label, findsOneWidget);
    expect(atRest.width, greaterThan(atRest.height * 2));
    expect(profileGap, greaterThanOrEqualTo(26));

    void expectStableAnchor() {
      final oval = tester.getRect(voice);
      expect(oval, atRest);
      expect(tester.getRect(profile).top - oval.bottom, profileGap);
    }

    void expectMedicineClear() {
      expect(tester.getRect(scroll), viewport);
      expectStableAnchor();
      final oval = tester.getRect(voice);
      expect(
        voice.hitTestable(),
        findsOneWidget,
        reason:
            'Oval $oval, medicine row ${tester.getRect(row)}, dock gap $profileGap',
      );
      expect(oval.overlaps(tester.getRect(scan)), isFalse);
      for (final card in [
        next,
        for (final dose in store.myDoses)
          find.byKey(ValueKey('home-${dose.id}')),
      ]) {
        final visibleCard = tester.getRect(card).intersect(viewport);
        expect(
          visibleCard.isEmpty || !visibleCard.overlaps(oval),
          isTrue,
          reason: 'Visible card $visibleCard intersects fixed oval $oval',
        );
      }
    }

    expect(voice.hitTestable(), findsOneWidget);
    expect(next.hitTestable(), findsOneWidget);
    expect(viewport.bottom, tester.getRect(scan).top);
    expect(tester.getRect(row).overlaps(atRest), isTrue);
    expect(tester.getRect(scan).top - atRest.bottom, 8);

    await tester.ensureVisible(row);
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expectMedicineClear();
    expect(tester.getRect(row).intersect(viewport), tester.getRect(row));
    expect(find.byKey(Key('toggle-${last.id}')).hitTestable(), findsOneWidget);
    for (final label in [
      last.medicineName,
      last.doseDescription,
      last.timeString,
    ]) {
      expect(
        find.descendant(of: row, matching: find.text(label)).hitTestable(),
        findsOneWidget,
      );
    }

    // Check the fade timing during a short drag to the end of the page.
    position.jumpTo(position.maxScrollExtent - 8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expectMedicineClear();
    final previousMotion = Motion.enabled;
    Motion.enabled = true;
    addTearDown(() => Motion.enabled = previousMotion);
    final fade = find.descendant(
      of: find
          .ancestor(of: voice, matching: find.byType(AnimatedOpacity))
          .first,
      matching: find.byType(FadeTransition),
    );
    final gesture = await tester.startGesture(tester.getCenter(scroll));
    await gesture.moveBy(const Offset(0, -48));
    await tester.pump();
    await tester.pump();
    expectStableAnchor();
    expect(voice.hitTestable(), findsNothing);
    await gesture.moveBy(const Offset(0, -24));
    await tester.pump(const Duration(milliseconds: 45));
    expectStableAnchor();
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      closeTo(0.5, 0.02),
    );
    // Release after the drag has no velocity so this assertion starts
    // from the scroll end, without waiting through a fling.
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 79));
    expectStableAnchor();
    expect(voice.hitTestable(), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(voice.hitTestable(), findsOneWidget);
    expect(label, findsOneWidget);
    expectMedicineClear();
    expect(scan.hitTestable(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 45));
    expectStableAnchor();
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      closeTo(0.5, 0.02),
    );
    await tester.pump(const Duration(milliseconds: 45));
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    expectMedicineClear();
    Motion.enabled = previousMotion;

    // As the app returns from a modal with a keyboard, only the modal should
    // respond to the transient inset, leaving the Home dock and oval in place.
    tester.view.padding = const FakeViewPadding(top: 100);
    tester.view.viewInsets = const FakeViewPadding(bottom: 480);
    await tester.pumpAndSettle();
    expectMedicineClear();
    tester.view.padding = const FakeViewPadding(top: 100, bottom: 61);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expectMedicineClear();

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expectMedicineClear();

    position.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expectStableAnchor();
    expect(next.hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(1080, 2050);
    await tester.pumpAndSettle();
    final shortScreenAnchor = tester.getRect(voice);
    final shortViewport = tester.getRect(scroll);
    expect(voice.hitTestable(), findsOneWidget);
    expect(shortViewport.bottom, tester.getRect(scan).top);
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expect(voice.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const Key('tile-diet'))).bottom,
      lessThan(shortScreenAnchor.top),
    );
    expect(tester.getRect(voice), shortScreenAnchor);
    expect(tester.getRect(scroll), shortViewport);
  });

  testWidgets('Ask Voice, Family Sync and Diet stay tappable without overlap', (
    tester,
  ) async {
    await pumpHome(tester);
    tester.view.physicalSize = const Size(1170, 2532);
    await tester.pumpAndSettle();

    final voice = find.byKey(const Key('home-ask-voice'));
    final anchor = tester.getRect(voice);

    Future<void> checkTile(Finder tile) async {
      await tester.ensureVisible(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pumpAndSettle();

      expect(tester.getRect(voice), anchor);
      expect(anchor.overlaps(tester.getRect(tile)), isFalse);
      expect(voice.hitTestable(), findsOneWidget);
      expect(tile.hitTestable(), findsOneWidget);
    }

    final family = find.byKey(const Key('tile-family'));
    await checkTile(family);
    await tester.tap(family);
    await tester.pumpAndSettle();
    expect(store.selectedTab, 5);

    await tester.tap(find.byKey(const Key('dock-Home')));
    await tester.pumpAndSettle();
    final diet = find.byKey(const Key('tile-diet'));
    await checkTile(diet);
    await tester.tap(diet);
    await tester.pumpAndSettle();
    expect(find.byType(DietPlanSheet), findsOneWidget);
  });

  testWidgets('Family Sync uses the singular for one remaining profile', (
    tester,
  ) async {
    await pumpHome(tester);
    for (final member in store.familyMembers.skip(1).toList()) {
      store.deleteFamilyMember(member.id);
    }
    await tester.pumpAndSettle();
    expect(find.text('1 profile'), findsOneWidget);
  });

  testWidgets('filters narrow the list; empty filter message', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('filter-taken')));
    await tester.pumpAndSettle();
    expect(find.text('Paracetamol 500 mg'), findsOneWidget);
    expect(find.text('Atorvastatin 10 mg'), findsNothing);

    await tester.tap(find.byKey(const Key('filter-pending')));
    await tester.pumpAndSettle();
    expect(find.text('Paracetamol 500 mg'), findsNothing);
    expect(find.text('Atorvastatin 10 mg'), findsOneWidget);
  });

  testWidgets(
    'Take Now marks the next dose, confirms, and moves to the next one',
    (tester) async {
      await pumpHome(tester);
      await tester.tap(find.byKey(const Key('home-take-now')));
      await tester.pumpAndSettle();
      expect(find.text('Dose Confirmed'), findsOneWidget);
      expect(
        find.text('Vitamin D3 1000 IU marked as successfully taken.'),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(store.todaySchedule[1].isTaken, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('home-next-card')),
          matching: find.text('Atorvastatin 10 mg'),
        ),
        findsOneWidget,
      );
      expect(find.text('2 of 3 completed'), findsOneWidget);
    },
  );

  testWidgets('all taken shows the celebration card', (tester) async {
    await pumpHome(tester);
    store.markAllDosesTaken();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-next-card')), findsNothing);
    expect(find.text('All Doses Completed!'), findsOneWidget);
  });

  testWidgets(
    '+30 Refill renews Paracetamol; the strip moves to Metformin (low stock)',
    (tester) async {
      await pumpHome(tester);
      await tester.tap(find.byKey(const Key('home-alert-refill')));
      await tester.pumpAndSettle();
      expect(store.medicines[0].stockCount, 54);
      expect(find.text('Metformin: 4 pills left'), findsOneWidget);
    },
  );

  testWidgets(
    'navigation: View All, Med Vault, Family, avatar; language pill opens the sheet',
    (tester) async {
      await pumpHome(tester);
      await tester.tap(find.byKey(const Key('home-view-all')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 1);

      store.selectedTab = 0;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tile-vault')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 3);

      store.selectedTab = 0;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tile-family')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 5);

      store.selectedTab = 0;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-avatar')));
      await tester.pumpAndSettle();
      expect(store.selectedTab, 6);

      store.selectedTab = 0;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-language')));
      await tester.pumpAndSettle();
      expect(find.byType(LanguageSheet), findsOneWidget);
    },
  );

  testWidgets('Ask Voice opens the voice assistant', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('home-ask-voice')));
    await tester.pumpAndSettle();
    expect(find.text('Ask by Voice'), findsOneWidget);
    expect(find.byKey(const Key('voice-input')), findsOneWidget);
    expect(find.byKey(const Key('voice-mic')), findsOneWidget);
  });

  testWidgets('Home SOS entry opens Emergency Help', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('home-sos')));
    await tester.pumpAndSettle();
    expect(find.text('Emergency Help'), findsOneWidget);
    expect(find.byKey(const Key('sos-start')), findsOneWidget);
  });

  testWidgets('all S10 Home tiles open their real sheets', (tester) async {
    await pumpHome(tester);
    for (final item in [
      ('tile-govt', 'Govt Schemes'),
      ('tile-insurance', 'Health Insurance'),
      ('tile-savings', 'Save Money on Meds'),
      ('tile-diet', 'Diet Plan'),
    ]) {
      await tester.tap(find.byKey(Key(item.$1)));
      await tester.pumpAndSettle();
      expect(find.text(item.$2), findsWidgets);
      await tester.tap(find.text('Close').last);
      await tester.pumpAndSettle();
    }
  });

  test(
    'ECG wave keeps the Swift R-peak and baseline (AppTheme.swift:272-295)',
    () {
      expect(EcgHeartbeat.cardiacDeflection(0.37), closeTo(0.96, 0.06));
      expect(EcgHeartbeat.cardiacDeflection(0.0).abs(), lessThan(0.02));
      expect(
        EcgHeartbeat.cardiacDeflection(1.37),
        closeTo(EcgHeartbeat.cardiacDeflection(0.37), 1e-9),
      );
    },
  );
}
