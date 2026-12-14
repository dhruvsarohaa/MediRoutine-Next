import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/doctor.dart';
import '../../store/app_store.dart';

Future<void> showBookDoctorSheet(BuildContext context, Doctor doctor) =>
    showIosSheet(context, (_) => BookDoctorSheet(doctor: doctor));

/// `BookDoctorModalView` (Views/DoctorAppointmentsView.swift:446-646).
///
/// Ported exactly, including two quirks of the iOS code: the chosen date and the "Video
/// Tele-Consultation" switch are shown but not saved (`bookAppointment` uses today's date and
/// `isVirtual: false`, :637-645), and the default slot "11:00 AM" is selected even for doctors
/// who do not offer it.
class BookDoctorSheet extends StatefulWidget {
  const BookDoctorSheet({super.key, required this.doctor});

  final Doctor doctor;

  @override
  State<BookDoctorSheet> createState() => _BookDoctorSheetState();
}

class _BookDoctorSheetState extends State<BookDoctorSheet> {
  late String _patient = context.read<AppStore>().userName;
  late DateTime _date = context.read<AppStore>().now.add(
    const Duration(days: 1),
  );
  String _slot = '11:00 AM';
  final _reason = TextEditingController(text: 'Regular follow-up consultation');
  bool _virtual = false;

  static const _orange = Color(0xFFFF9500);

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = context.read<AppStore>().now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year, now.month, now.day), // in: Date()...
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _confirm() async {
    final store = context.read<AppStore>();
    final doctor = widget.doctor;
    store.bookAppointment(
      doctor: doctor,
      slot: _slot,
      reason: _reason.text,
      patientName: _patient,
    );
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const UiText('Appointment Confirmed!'),
        content: UiText(
          'Your slot with ${doctor.name} has been confirmed for $_slot. Digital token pass generated.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const UiText('OK'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final d = widget.doctor;

    return IosSheetScaffold(
      title: 'Book Doctor',
      leading: SheetPillButton(
        label: 'Cancel',
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 20),
        children: [
          FormSection(
            header: 'Doctor Profile',
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.badge,
                    size: 30,
                    color: AppColors.primaryRed,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        UiText(
                          d.specialty,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.primaryRed,
                          ),
                        ),
                        const SizedBox(height: 2),
                        UiText(
                          d.hospital,
                          style: TextStyle(fontSize: 12, color: p.secondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          FormSection(
            header: 'Patient Selection',
            children: [
              Row(
                children: [
                  Expanded(
                    child: UiText(
                      'Patient',
                      style: TextStyle(fontSize: 17, color: p.text),
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: const Key('book-patient'),
                    onSelected: (v) => setState(() => _patient = v),
                    itemBuilder: (_) => [
                      for (final m in store.familyMembers)
                        PopupMenuItem(
                          value: m.name,
                          child: UiText(
                            context.read<AppStore>().memberLabel(m),
                          ),
                        ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UiText(
                          () {
                            final m = store.familyMembers.where(
                              (m) => m.name == _patient,
                            );
                            return m.isEmpty
                                ? _patient
                                : context.read<AppStore>().memberLabel(m.first);
                          }(),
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
          FormSection(
            header: 'Appointment & Slot Selection',
            children: [
              Row(
                children: [
                  Expanded(
                    child: UiText(
                      'Consultation Date',
                      style: TextStyle(fontSize: 17, color: p.text),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('book-date'),
                    onTap: _pickDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x1F767680),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: UiText(
                        DateFormat(
                          'd MMM yyyy',
                          uiDateLocale(context),
                        ).format(_date),
                        style: TextStyle(fontSize: 17, color: p.text),
                      ),
                    ),
                  ),
                ],
              ),
              _slotsBlock(p, d),
              Row(
                children: [
                  Expanded(
                    child: UiText(
                      'Video Tele-Consultation',
                      style: TextStyle(fontSize: 17, color: p.text),
                    ),
                  ),
                  CupertinoSwitch(
                    key: const Key('book-virtual'),
                    value: _virtual,
                    onChanged: (v) => setState(() => _virtual = v),
                  ),
                ],
              ),
              TextField(
                key: const Key('book-reason'),
                controller: _reason,
                style: TextStyle(fontSize: 17, color: p.text),
                decoration: InputDecoration(
                  hintText: uiCopy(context, 'Reason / Symptoms'),
                  hintStyle: TextStyle(
                    color: p.secondary.withValues(alpha: 0.5),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          GradientActionButton(
            key: const Key('book-confirm'),
            label: 'Confirm Booking (${d.consultationFee})',
            onTap: _confirm,
          ),
        ],
      ),
    );
  }

  /// Slot grid (:486-593): open slots are selectable; booked, OT and lunch slots are shown struck out.
  Widget _slotsBlock(Palette p, Doctor d) {
    Widget disabled(
      String slot,
      String label,
      Color dot,
      Color labelColor,
      Color fill,
    ) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
            ),
            const SizedBox(width: 3),
            UiText(
              slot,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: p.secondary,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        UiText(
          label,
          style: TextStyle(
            fontSize: 8,
            fontWeight: FontWeight.bold,
            color: labelColor,
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: UiText(
                'Select Time Slot',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
            ),
            UiText(
              '🔴 Booked • 🟢 Open',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: p.secondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final w = (box.maxWidth - 16) / 3;
            Widget box3(
              Widget child,
              Color fill, {
              Key? key,
              VoidCallback? onTap,
            }) => GestureDetector(
              key: key,
              onTap: onTap,
              child: Container(
                width: w,
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: child,
              ),
            );
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final slot in d.availableSlots)
                  box3(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _slot == slot
                                    ? Colors.white
                                    : AppColors.neonGreen,
                              ),
                            ),
                            const SizedBox(width: 3),
                            UiText(
                              slot,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _slot == slot
                                    ? Colors.white
                                    : AppColors.neonGreen,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Opacity(
                          opacity: 0.8,
                          child: UiText(
                            'Available',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w600,
                              color: _slot == slot
                                  ? Colors.white
                                  : AppColors.neonGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                    _slot == slot
                        ? AppColors.primaryRed
                        : AppColors.neonGreen.withValues(alpha: 0.14),
                    key: Key('slot-$slot'),
                    onTap: () {
                      setState(() => _slot = slot);
                      Haptics.light();
                    },
                  ),
                for (final slot in d.filledSlots)
                  box3(
                    disabled(
                      slot,
                      'Booked',
                      p.secondary.withValues(alpha: 0.6),
                      p.secondary,
                      p.secondary,
                    ),
                    p.secondary.withValues(alpha: 0.12),
                  ),
                for (final slot in d.surgerySlots)
                  box3(
                    disabled(
                      slot,
                      'In OT / Rounds',
                      _orange.withValues(alpha: 0.7),
                      _orange,
                      _orange,
                    ),
                    _orange.withValues(alpha: 0.12),
                  ),
                for (final slot in d.breakSlots)
                  box3(
                    disabled(
                      slot,
                      'Lunch Break',
                      p.secondary.withValues(alpha: 0.4),
                      p.secondary.withValues(alpha: 0.8),
                      p.secondary,
                    ),
                    p.secondary.withValues(alpha: 0.08),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
