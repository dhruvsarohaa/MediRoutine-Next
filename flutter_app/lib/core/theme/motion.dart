import 'package:material_ui/material_ui.dart';

/// Whether looping decorative animations run (ECG trace, halos, sweeps, breathing glows).
/// Off when the OS asks for reduced motion (like `accessibilityReduceMotion` in
/// HomeDashboardView.swift:572) or when tests/renders set [enabled] to false.
class Motion {
  const Motion._();

  static bool enabled = true;

  static bool of(BuildContext context) =>
      enabled && !MediaQuery.disableAnimationsOf(context);
}
