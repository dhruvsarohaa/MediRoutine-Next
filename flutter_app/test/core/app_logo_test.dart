import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/widgets/app_logo.dart';

void main() {
  testWidgets(
    'the logo paints at every animation stage, with and without tile',
    (tester) async {
      for (final (ecg, beat, clock) in [
        (0.0, 0.0, 0.0),
        (0.4, 0.5, 0.3),
        (1.0, 1.0, 1.0),
      ]) {
        for (final tile in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Center(
                child: AppLogo(ecg: ecg, beat: beat, clock: clock, tile: tile),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        }
      }
      expect(find.byType(AppLogo), findsOneWidget);
    },
  );

  testWidgets('wordmark shows the name and tagline', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: AppWordmark())),
    );
    expect(find.text('Smart Reminders'), findsOneWidget);
    expect(find.textContaining('Routine', findRichText: true), findsOneWidget);
  });

  test('the painter repaints only when an animation value changes', () {
    const a = LogoPainter();
    expect(a.shouldRepaint(const LogoPainter()), isFalse);
    expect(a.shouldRepaint(const LogoPainter(ecg: 0.5)), isTrue);
  });
}
