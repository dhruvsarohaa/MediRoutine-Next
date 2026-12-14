import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Presents [builder] like a SwiftUI `.sheet` (large detent): nearly full height, rounded top,
/// drag-to-dismiss. Shared by every root sheet of `MainTabView`.
Future<T?> showIosSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Palette.of(context).screen,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: builder,
  );
}

/// `NavigationView` + inline `.navigationTitle` + toolbar buttons, as the iOS 26 sheets in the
/// screenshots show it (glass pill buttons, centred bold title).
class IosSheetScaffold extends StatelessWidget {
  const IosSheetScaffold({
    super.key,
    required this.title,
    required this.child,
    this.leading,
    this.trailing,
    this.titleIcon,
  });

  final String title;
  final Widget child;
  final Widget? leading;
  final Widget? trailing;
  final Widget? titleIcon;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Column(
      children: [
        SizedBox(
          width: double.infinity, // without this the Stack shrinks to the title and the buttons overlap it
          height: 64,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: leading == null ? 16 : 108,
                    end: trailing == null ? 28 : 108,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (titleIcon != null) ...[
                        titleIcon!,
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: UiText(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (leading != null)
                PositionedDirectional(start: 12, child: leading!),
              if (trailing != null)
                PositionedDirectional(end: 12, child: trailing!),
            ],
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// iOS 26 toolbar button: glass pill with a soft shadow.
class SheetPillButton extends StatelessWidget {
  const SheetPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color,
    this.bold = false,
    this.fontSize = 17,
    this.weight,
  });

  final String label;
  final VoidCallback onTap;

  /// Text colour; defaults to the primary label colour.
  final Color? color;
  final bool bold;
  final double fontSize;

  /// Overrides [bold] when set.
  final FontWeight? weight;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final radius = BorderRadius.circular(10);
    return Material(
      color: p.card,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: p.line),
        borderRadius: radius,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 94),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Center(
              widthFactor: 1,
              child: UiText(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: fontSize.clamp(12, 15).toDouble(),
                  color: color ?? p.text,
                  fontWeight:
                      weight ?? (bold ? FontWeight.w600 : FontWeight.w500),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
