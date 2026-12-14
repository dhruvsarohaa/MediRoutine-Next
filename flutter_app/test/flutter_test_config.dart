import 'dart:async';

import 'package:mediroutine/core/theme/motion.dart';

/// Applies to every test file: freeze looping decorative animations (ECG, halos, sweeps) so
/// `pumpAndSettle` can settle and parity renders are deterministic.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Motion.enabled = false;
  await testMain();
}
