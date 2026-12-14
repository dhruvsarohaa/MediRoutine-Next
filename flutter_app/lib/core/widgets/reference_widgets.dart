import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'sheet_scaffold.dart';

/// Shared app-styled sections for the source-reference sheets.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color,
    this.gradient,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Gradient? gradient;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: gradient == null && color == null
        ? liquidGlassDecoration(
            dark: Palette.of(context).isDark,
            radius: 18,
            elevation: 2,
          )
        : BoxDecoration(
            color: color,
            gradient: gradient,
            borderRadius: BorderRadius.circular(18),
          ),
    child: child,
  );
}

class ReferenceSheet extends StatelessWidget {
  const ReferenceSheet({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.accent = AppColors.primaryRed,
  });
  final String title;
  final Widget child;
  final IconData? icon;
  final Color accent;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .94,
    child: IosSheetScaffold(
      title: title,
      titleIcon: icon == null ? null : Icon(icon, color: accent, size: 20),
      leading: SheetPillButton(
        label: 'Close',
        color: accent,
        onTap: () => Navigator.pop(context),
      ),
      child: child,
    ),
  );
}

InputDecoration plainFieldDecoration(BuildContext context, String hint) =>
    InputDecoration(
      hintText: uiCopy(context, hint),
      isDense: true,
      contentPadding: EdgeInsets.zero,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
    );

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => UiText(
    text,
    style: mono(11, FontWeight.bold, color ?? Palette.of(context).secondary),
  );
}

class ReviewText extends StatelessWidget {
  const ReviewText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => UiText(
    '${uiCopy(context, text)} (medical review)',
    style: TextStyle(
      fontSize: 11,
      height: 1.25,
      color: Palette.of(context).secondary,
    ),
  );
}

class PopupChoice extends StatelessWidget {
  const PopupChoice({
    super.key,
    required this.value,
    required this.values,
    required this.onSelected,
  });
  final String value;
  final List<String> values;
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final v in values) PopupMenuItem(value: v, child: UiText(v)),
    ],
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        UiText(
          value,
          style: TextStyle(fontSize: 15, color: Palette.of(context).secondary),
        ),
        Icon(Icons.unfold_more, size: 18, color: Palette.of(context).secondary),
      ],
    ),
  );
}

class ReferenceLine extends StatelessWidget {
  const ReferenceLine(
    this.label,
    this.value, {
    super.key,
    this.icon,
    this.color = AppColors.cyberCyan,
  });
  final String label, value;
  final IconData? icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiText(
                label,
                style: TextStyle(
                  fontSize: 10,
                  color: Palette.of(context).secondary,
                ),
              ),
              UiText(
                value,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Palette.of(context).text,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
