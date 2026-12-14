import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../models/doctor.dart';
import '../../store/app_store.dart';
import 'nearby_doctors.dart';
import 'clinic_bookings.dart';

/// Doctors tab, ported from `DoctorAppointmentsView` (Views/DoctorAppointmentsView.swift:3-188).
class DoctorsScreen extends StatefulWidget {
  const DoctorsScreen({super.key});

  @override
  State<DoctorsScreen> createState() => _DoctorsScreenState();
}

class _DoctorsScreenState extends State<DoctorsScreen> {
  int _tab = 0;

  Palette get _p => Palette.of(context);

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = _p;
    return Scaffold(
      backgroundColor: p.screen,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header (:31-62). The wording "certified specialists" is softened (Q6).
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        UiText(
                          'Doctor Consultations',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: p.text,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        UiText(
                          'Find nearby doctors and clinics',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: p.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Sub navigation (:65-82)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: _TabPill(
                      key: const Key('doctors-tab-find'),
                      title: 'Find Doctors',
                      icon: Icons.search,
                      selected: _tab == 0,
                      onTap: () => setState(() => _tab = 0),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _TabPill(
                      key: const Key('doctors-tab-bookings'),
                      title: 'Bookings (${store.clinicBookings.length})',
                      icon: Icons.edit_calendar,
                      selected: _tab == 1,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _TabPill(
                      key: const Key('doctors-tab-vault'),
                      title: 'Vault (${store.medicalDocuments.length})',
                      icon: Icons.folder,
                      selected: false,
                      onTap: () => store.selectedTab = 3,
                    ),
                  ),
                ],
              ),
            ),
            if (_tab == 0)
              Expanded(
                child: NearbyDoctors(
                  onBookingSaved: () {
                    if (mounted) setState(() => _tab = 1);
                  },
                ),
              )
            else
              const Expanded(child: ClinicBookings()),
          ],
        ),
      ),
    );
  }
}

/// `TabPill` (:748-774).
class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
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
    final fg = selected ? Colors.white : p.text;
    return GestureDetector(
      onTap: () {
        Haptics.light();
        onTap();
      },
      child: Container(
        height: 38,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primaryRed
              : p.secondary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(100),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 6),
                UiText(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: fg,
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

/// `AppointmentPassCard` (:351-443).
class AppointmentPassCard extends StatelessWidget {
  const AppointmentPassCard({
    super.key,
    required this.appointment,
    required this.onViewPass,
  });

  final DoctorAppointment appointment;
  final VoidCallback onViewPass;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final a = appointment;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: liquidGlassDecoration(
        radius: 18,
        elevation: 4,
        dark: p.isDark,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.neonGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.neonGreen,
                        ),
                      ),
                      const SizedBox(width: 6),
                      UiText(
                        a.status.value.toUpperCase(),
                        style: mono(10, FontWeight.w800, AppColors.neonGreen),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: UiText(
                      a.tokenNumber,
                      style: mono(13, FontWeight.w800, AppColors.primaryRed),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.primaryRed.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.medical_services_outlined,
                  size: 24,
                  color: AppColors.primaryRed,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      a.doctor.name,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    UiText(
                      '${a.doctor.specialty} • ${a.doctor.hospital}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: p.secondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    UiText(
                      'Patient: ${a.patientName}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.cyberCyan,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: p.secondary.withValues(alpha: 0.25)),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 14, color: p.secondary),
              const SizedBox(width: 6),
              Flexible(
                child: UiText(
                  a.formattedDate,
                  style: mono(12, FontWeight.bold, p.text),
                ),
              ),
              const Spacer(),
              Icon(Icons.schedule, size: 14, color: p.secondary),
              const SizedBox(width: 6),
              UiText(a.timeSlot, style: mono(12, FontWeight.bold, p.text)),
            ],
          ),
          const SizedBox(height: 14),
          GestureDetector(
            key: Key('view-pass-${a.id}'),
            onTap: onViewPass,
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primaryRed,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.qr_code_2, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: UiText(
                        'View Digital Clinic Pass',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
