import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../models/app_language.dart';
import '../../store/app_store.dart';

/// "Preferences" card of `ProfileView` (Views/ProfileView.swift:525-585): Dark Mode toggle and
/// Language menu. Ported early (S3) so theme and language can be switched; the rest of Profile is S7.
class PreferencesCard extends StatelessWidget {
  const PreferencesCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: UiText(
              'Preferences',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: p.secondary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: liquidGlassDecoration(
              radius: 18,
              elevation: 5,
              dark: p.isDark,
            ), // .modernCard(cornerRadius: 18)
            child: Column(
              children: [
                Row(
                  children: [
                    _iconCircle(
                      Icons.dark_mode,
                      const Color(0xFFAF52DE),
                    ), // Color.purple
                    const SizedBox(width: 12),
                    Expanded(
                      child: _labels(
                        p,
                        'Dark Mode',
                        'OLED high-contrast interface',
                      ),
                    ),
                    // SwiftUI Toggle -> the iOS-style switch on every platform (green when on).
                    CupertinoSwitch(
                      key: const Key('pref-dark-mode'),
                      value: store.isDarkMode,
                      onChanged: (v) => store.isDarkMode = v,
                    ),
                  ],
                ),
                Divider(height: 24, color: p.secondary.withValues(alpha: 0.25)),
                Row(
                  children: [
                    _iconCircle(
                      Icons.language,
                      const Color(0xFF007AFF),
                    ), // Color.blue
                    const SizedBox(width: 12),
                    Expanded(
                      child: _labels(
                        p,
                        'Language / भाषा',
                        'English + Regional Languages',
                      ),
                    ),
                    PopupMenuButton<AppLanguage>(
                      key: const Key('pref-language'),
                      initialValue: store.currentLanguage,
                      onSelected: (l) => store.currentLanguage = l,
                      itemBuilder: (_) => [
                        for (final l in AppLanguage.values)
                          PopupMenuItem(value: l, child: UiText(l.value)),
                      ],
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          UiText(
                            store.currentLanguage.value,
                            style: const TextStyle(
                              fontSize: 17,
                              color: Color(0xFF007AFF),
                            ),
                          ),
                          const Icon(
                            Icons.unfold_more,
                            size: 18,
                            color: Color(0xFF007AFF),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconCircle(IconData icon, Color color) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color.withValues(alpha: 0.15),
    ),
    child: Icon(icon, color: color, size: 20),
  );

  Widget _labels(Palette p, String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      UiText(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.text,
        ),
      ),
      const SizedBox(height: 2),
      UiText(subtitle, style: TextStyle(fontSize: 12, color: p.secondary)),
    ],
  );
}
