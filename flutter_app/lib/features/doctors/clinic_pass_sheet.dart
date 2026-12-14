import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/doctor.dart';

Future<void> showClinicPassSheet(
  BuildContext context,
  DoctorAppointment appointment,
) => showIosSheet(context, (_) => ClinicPassSheet(appointment: appointment));

/// `DigitalClinicPassView` (Views/DoctorAppointmentsView.swift:649-745). As in Swift, the QR
/// image is a decorative glyph, not a scannable code.
class ClinicPassSheet extends StatelessWidget {
  const ClinicPassSheet({super.key, required this.appointment});

  final DoctorAppointment appointment;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final a = appointment;
    Widget row(String label, String value, {FontWeight w = FontWeight.bold}) =>
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiText(label, style: TextStyle(fontSize: 13, color: p.secondary)),
              const SizedBox(width: 12),
              Expanded(
                child: UiText(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 13, fontWeight: w, color: p.text),
                ),
              ),
            ],
          ),
        );

    return IosSheetScaffold(
      title: 'Digital Pass',
      trailing: SheetPillButton(
        label: 'Done',
        bold: true,
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 30),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: p.isDark ? const Color(0xFF1C1C1E) : Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          UiText(
                            'CLINIC ENTRY PASS',
                            style: mono(
                              11,
                              FontWeight.w800,
                              AppColors.primaryRed,
                            ),
                          ),
                          const SizedBox(height: 2),
                          UiText(
                            a.doctor.hospital,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: p.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primaryRed,
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: UiText(
                        a.tokenNumber,
                        style: mono(16, FontWeight.w800, Colors.white),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: p.secondary.withValues(alpha: 0.25)),
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.qr_code_2,
                      size: 140,
                      color: Colors.black,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                UiText(
                  'Scan at clinic reception for priority check-in',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: p.secondary,
                  ),
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: p.secondary.withValues(alpha: 0.25)),
                const SizedBox(height: 8),
                row('Doctor:', a.doctor.name),
                row('Patient:', a.patientName),
                row('Date & Slot:', '${a.formattedDate} • ${a.timeSlot}'),
                row('Reason:', a.reasonForVisit, w: FontWeight.w500),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
