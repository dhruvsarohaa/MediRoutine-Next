import 'package:mediroutine/core/i18n/ui_text.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/motion.dart';

/// `LiquidGlassBottomDock` (Views/MainTabView.swift:117-177): Home, Schedule, [Scan], Doctors, Profile.
class GlassDock extends StatelessWidget {
  const GlassDock({
    super.key,
    required this.selectedTab,
    required this.onSelect,
    required this.onScan,
  });

  static const double scanOverhang = 12;

  final int selectedTab;
  final ValueChanged<int> onSelect;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          DecoratedBox(
            decoration: liquidGlassDecoration(radius: 16, dark: p.isDark),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  _DockTab(
                    title: 'Home',
                    icon: Icons.home_outlined,
                    selected: selectedTab == 0,
                    onTap: () => onSelect(0),
                  ),
                  _DockTab(
                    title: 'Schedule',
                    icon: Icons.calendar_month_outlined,
                    selected: selectedTab == 1,
                    onTap: () => onSelect(1),
                  ),
                  const SizedBox(width: 64, height: 52),
                  _DockTab(
                    title: 'Doctors',
                    icon: Icons.medical_services_outlined,
                    selected: selectedTab == 2 || selectedTab == 3,
                    onTap: () => onSelect(2),
                  ),
                  _DockTab(
                    title: 'Profile',
                    icon: Icons.account_circle_outlined,
                    selected:
                        selectedTab == 4 ||
                        selectedTab == 5 ||
                        selectedTab == 6,
                    onTap: () => onSelect(6),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: -scanOverhang,
            child: _ScanButton(onTap: onScan),
          ),
        ],
      ),
    );
  }
}

/// `SleekDockTabButton` (MainTabView.swift:296-336).
class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.title,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = selected ? p.accent : p.secondary;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: uiCopy(context, title),
        child: GestureDetector(
          key: Key('dock-$title'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.light();
            onTap();
          },
          child: SizedBox(
            height: 48,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 26,
                  child: AnimatedContainer(
                    width: 40,
                    duration: Motion.of(context)
                        ? const Duration(milliseconds: 150)
                        : Duration.zero,
                    curve: Curves.easeOut,
                    decoration: BoxDecoration(
                      color: selected ? p.accentSurface : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 19, color: color),
                  ),
                ),
                const SizedBox(height: 4),
                UiText(
                  title,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary shortcut shared by the root tabs.
class _ScanButton extends StatefulWidget {
  const _ScanButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_ScanButton> createState() => _ScanButtonState();
}

class _ScanButtonState extends State<_ScanButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      button: true,
      label: uiCopy(context, 'AI Scan'),
      child: GestureDetector(
        key: const Key('dock-scan'),
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          Haptics.medium();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: Motion.of(context)
              ? const Duration(milliseconds: 120)
              : Duration.zero,
          curve: Curves.easeOut,
          child: SizedBox(
            width: 64,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.document_scanner_outlined,
                      size: 21,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                UiText(
                  'Scan',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
