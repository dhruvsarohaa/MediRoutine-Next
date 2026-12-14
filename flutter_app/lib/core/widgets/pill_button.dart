import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Compact pill used for the app's navigation and action controls.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.foreground,
    this.background,
    this.gradient,
    this.icon,
    this.fontSize = 13,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
  });
  final String label;
  final VoidCallback onTap;
  final Color foreground;
  final Color? background;
  final Gradient? gradient;
  final IconData? icon;
  final double fontSize;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final inset = padding.horizontal == 0
        ? padding.add(const EdgeInsets.symmetric(horizontal: 12))
        : padding;
    final radius = BorderRadius.circular(10);
    final fill = gradient == AppColors.heroRedGradient
        ? AppColors.primaryRed
        : background;
    final decoration = BoxDecoration(
      color: gradient == null || gradient == AppColors.heroRedGradient
          ? fill
          : null,
      gradient: gradient == AppColors.heroRedGradient ? null : gradient,
      borderRadius: radius,
      border: fill == p.card ? Border.all(color: p.line) : null,
    );
    return Semantics(
      button: true,
      label: uiCopy(context, label),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: decoration,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: inset,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 15, color: foreground),
                        const SizedBox(width: 4),
                      ],
                      UiText(
                        label,
                        style: TextStyle(
                          color: foreground,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CircleAction extends StatelessWidget {
  const CircleAction({
    super.key,
    required this.icon,
    required this.onTap,
    required this.color,
    required this.foreground,
    required this.label,
  });
  final IconData icon;
  final VoidCallback onTap;
  final Color color;
  final Color foreground;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, color: foreground, size: 18),
      ),
    ),
  );
}
