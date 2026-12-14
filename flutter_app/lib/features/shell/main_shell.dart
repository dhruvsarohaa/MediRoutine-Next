import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../store/app_store.dart';
import '../doctors/doctors_screen.dart';
import '../family/family_screen.dart';
import '../home/home_screen.dart';
import '../profile/profile_screen.dart';
import '../scanner/scanner_sheet.dart';
import '../schedule/schedule_screen.dart';
import '../vault/vault_screen.dart';
import 'glass_dock.dart';

/// `MainTabView` (Views/MainTabView.swift:3-114): tab content switched on `store.selectedTab`
/// with the glass dock on top. Tabs 4 and 6 both show Profile; 3 (Vault) and 5 (Family) have no
/// dock button and are reached from other screens.
class MainShell extends StatelessWidget {
  const MainShell({super.key});

  @override
  Widget build(BuildContext context) {
    // Only the selected tab matters here; every other store change is handled by the tab itself.
    final (tab, schedule) = context
        .select<AppStore, (int, ScheduleViewRequest?)>(
          (s) => (s.selectedTab, s.scheduleViewRequest),
        );
    final store = context.read<AppStore>();
    final dock = SafeArea(
      top: false,
      maintainBottomViewPadding: tab == 0,
      child: GlassDock(
        selectedTab: tab,
        onSelect: (t) => store.selectedTab = t,
        onScan: () => showPrescriptionScanner(context),
      ),
    );
    return Scaffold(
      backgroundColor: Palette.of(context).screen,
      resizeToAvoidBottomInset:
          false, // .ignoresSafeArea(.keyboard, edges: .bottom) (:64)
      body: Column(
        children: [
          Expanded(child: _tab(tab, schedule)),
          const SizedBox(height: GlassDock.scanOverhang),
          dock,
        ],
      ),
    );
  }

  /// `switch store.selectedTab` (:11-55).
  Widget _tab(int tab, ScheduleViewRequest? schedule) {
    switch (tab) {
      case 1:
        return ScheduleScreen(key: ObjectKey(schedule), initialView: schedule);
      case 2:
        return const DoctorsScreen();
      case 3:
        return const VaultScreen();
      case 4:
      case 6:
        return const ProfileScreen();
      case 5:
        return const FamilyScreen();
      case 0:
      default:
        return const HomeScreen();
    }
  }
}
