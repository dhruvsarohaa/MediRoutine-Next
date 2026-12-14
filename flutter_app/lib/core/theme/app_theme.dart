import 'package:material_ui/material_ui.dart';

/// Font families. iOS uses SF Pro Rounded (`design: .rounded`); Nunito is the bundled stand-in.
class AppFonts {
  const AppFonts._();

  static const rounded = 'Nunito';
}

/// Colours from `enum AppTheme` (Services/AppTheme.swift:3-79).
class AppColors {
  const AppColors._();
  static const onAccent = Color(0xFFFFFFFF);
  static const welfareAmber = Color(0xFFF59E0B);
  static const primaryRed = Color(0xFFCB2647); // :5
  static const primaryGradientStart = Color(0xFFC92B49); // :6
  static const primaryGradientEnd = Color(0xFFB51E3D); // :7
  static const cyberCyan = Color(0xFF087B91); // :10
  static const neonGreen = Color(0xFF238460); // :11
  static const quantumPurple = Color(0xFF7652A2); // :12
  static const electricAmber = Color(0xFFFBAF1E); // :13
  static const cardBackgroundDark = Color(0xFF24252C); // :17
  static const screenBackgroundLight = Color(0xFFF6F5F7); // :19
  static const screenBackgroundDark = Color(0xFF15161B); // :20
  static const alertOrange = Color(0xFFF97316); // :23

  /// SwiftUI `.secondary` label colour (iOS: #3C3C43 at 60% in light mode).
  static const secondaryLight = Color(0xFF62606A);

  static const heroRedGradient = LinearGradient(
    colors: [primaryGradientStart, primaryGradientEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color fromHex(String hex) =>
      Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16));
}

/// Light/dark colours the Swift views pick with `store.isDarkMode` / `colorScheme == .dark`.
/// Follows the app theme's brightness, which is driven by `AppStore.isDarkMode`.
class Palette {
  const Palette._(this.isDark);

  static const light = Palette._(false);
  static const dark = Palette._(true);

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  final bool isDark;

  Color get screen =>
      isDark ? AppColors.screenBackgroundDark : AppColors.screenBackgroundLight;

  Color get card => isDark ? const Color(0xFF202127) : Colors.white;

  Color get field => isDark ? AppColors.cardBackgroundDark : Colors.white;

  Color get text => isDark ? const Color(0xFFF2EFF1) : const Color(0xFF25232A);

  Color get secondary =>
      isDark ? const Color(0xFFB0ACB8) : AppColors.secondaryLight;

  Color get line => isDark ? const Color(0xFF393842) : const Color(0xFFE6E2E8);

  Color get accent => isDark ? const Color(0xFFFF8EA3) : AppColors.primaryRed;

  Color get accentSurface =>
      isDark ? const Color(0xFF39242E) : const Color(0xFFF9E8EC);

  /// Reminder promo card (MedicineScheduleView:260).
  Color get promo => isDark ? const Color(0xFF231E14) : const Color(0xFFFFFBEB);
}

/// Standard raised surface used by cards and action groups.
BoxDecoration liquidGlassDecoration({
  double radius = 16,
  Color? accent,
  double elevation = 6,
  bool dark = false,
}) {
  final p = dark ? Palette.dark : Palette.light;
  return BoxDecoration(
    color: p.card,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: p.line),
    boxShadow: [
      if (!dark && elevation >= 6)
        const BoxShadow(
          color: Color(0x0C25232A),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
    ],
  );
}

/// SwiftUI `.font(.system(size:weight:design: .monospaced))`.
TextStyle mono(double size, FontWeight weight, Color color) => TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: const ['Courier New', 'Courier'],
  fontSize: size,
  fontWeight: weight,
  color: color,
);
