import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Honest placeholder for a tab whose screen is ported in a later slice.
class PendingTab extends StatelessWidget {
  const PendingTab({
    super.key,
    required this.title,
    required this.icon,
    required this.slice,
    required this.swiftFile,
  });

  final String title;
  final IconData icon;
  final String slice;
  final String swiftFile;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return ColoredBox(
      color: p.screen,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 120),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 48,
                  color: AppColors.primaryRed.withValues(alpha: 0.8),
                ),
                const SizedBox(height: 16),
                UiText(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 8),
                UiText(
                  'Being ported in slice $slice\n($swiftFile)',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: p.secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
