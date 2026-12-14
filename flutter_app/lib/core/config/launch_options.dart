import '../../store/app_store.dart';

/// The Swift app's launch arguments (MediRoutineApp.swift:6, DataStore.swift:132-144) as
/// `--dart-define`s, e.g. `flutter run --dart-define NO_SPLASH=true --dart-define TAB=1`.
///
/// | Swift          | Flutter                    |
/// |----------------|----------------------------|
/// | `-noSplash`    | `NO_SPLASH=true`           |
/// | `-dark`        | `DARK=true`                |
/// | `-tab N`       | `TAB=N`                    |
/// | `-addMed`      | `ADD_MED=true`             |
/// | `-sos`         | `SOS=true`                |
class LaunchOptions {
  const LaunchOptions({
    this.noSplash = false,
    this.dark = false,
    this.tab,
    this.addMedicine = false,
    this.sos = false,
  });

  const LaunchOptions.fromEnvironment()
    : noSplash = const bool.fromEnvironment('NO_SPLASH'),
      dark = const bool.fromEnvironment('DARK'),
      tab = const bool.hasEnvironment('TAB')
          ? const int.fromEnvironment('TAB')
          : null,
      addMedicine = const bool.fromEnvironment('ADD_MED'),
      sos = const bool.fromEnvironment('SOS');

  final bool noSplash;
  final bool dark;
  final int? tab;
  final bool addMedicine;
  final bool sos;

  /// Same order and effect as `DataStore.init` (:132-144): `-dark` sets (and persists) dark mode.
  void applyTo(AppStore store) {
    if (dark) store.isDarkMode = true;
    if (tab != null) store.selectedTab = tab!;
  }
}
