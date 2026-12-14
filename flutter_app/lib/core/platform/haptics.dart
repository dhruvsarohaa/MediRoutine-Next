import 'package:flutter/services.dart';

/// `HapticManager` (HapticManager.swift). On web these calls do nothing.
class Haptics {
  const Haptics._();

  static void success() => HapticFeedback.mediumImpact();
  static void warning() => HapticFeedback.heavyImpact();
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
}
