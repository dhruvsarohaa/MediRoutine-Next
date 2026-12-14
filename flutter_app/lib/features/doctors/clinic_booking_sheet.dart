import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n/ui_text.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../store/app_store.dart';
import 'doctor_directory_api.dart';

Future<bool> openClinicDialer(ClinicAppointmentContact contact) async {
  try {
    return defaultTargetPlatform == TargetPlatform.android
        ? await const MethodChannel('mediroutine/clinic_dialer')
                  .invokeMethod<bool>('dial', contact.phone) ==
              true
        : await launchUrl(
            Uri(scheme: 'tel', path: contact.phone),
            mode: LaunchMode.externalApplication,
          );
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

class ClinicBookingSheet extends StatefulWidget {
  const ClinicBookingSheet({super.key, required this.profile});

  final DoctorProfile profile;

  @override
  State<ClinicBookingSheet> createState() => _ClinicBookingSheetState();
}

class _ClinicBookingSheetState extends State<ClinicBookingSheet> {
  late final _openedFamily = context.read<AppStore>().sync.familyCode;
  late String? _patientId = context.read<AppStore>().thisPhoneProfile?.id;
  late ClinicAppointmentContact? _contact =
      widget.profile.appointmentContacts.firstOrNull;
  DateTime? _date;
  TimeOfDay? _time;
  bool _confirmed = false;
  bool _share = true;
  bool _openingPhone = false;
  String? _error;

  Future<void> _dial() async {
    final contact = _contact;
    if (contact == null || _openingPhone) return;
    setState(() => _openingPhone = true);
    final opened = await openClinicDialer(contact);
    if (mounted) {
      setState(() {
        _openingPhone = false;
        _error = opened ? null : 'Could not open the phone dialer.';
      });
    }
  }

  Future<void> _chooseDate() async {
    final now = context.read<AppStore>().now;
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: today,
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  Future<void> _chooseTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (mounted && time != null) setState(() => _time = time);
  }

  void _save() {
    if (!_confirmed || _date == null || _time == null) return;
    final date = _date!;
    final time = _time!;
    final store = context.read<AppStore>();
    final startsAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (startsAt.isBefore(store.now)) {
      setState(() => _error = 'Choose a future appointment time.');
      return;
    }
    final booking = widget.profile.confirmedBooking(
      contact: _contact,
      patientId: _patientId,
      startsAt: startsAt,
    );
    final saved = store.saveClinicBooking(
      booking,
      shareWithFamily: _share && _patientId != null ? _openedFamily : null,
    );
    if (!saved) {
      setState(
        () => _error =
            'The selected profile or family changed. Reopen this form.',
      );
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final profile = widget.profile;
    final contacts = profile.appointmentContacts;
    final contact = _contact;
    final member = store.familyMembers
        .where((m) => m.id == _patientId)
        .firstOrNull;
    final p = Palette.of(context);
    return IosSheetScaffold(
      title: 'Clinic booking',
      trailing: SheetPillButton(
        label: 'Close',
        onTap: () => Navigator.pop(context),
      ),
      child: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            FormSection(
              children: [
                Text(
                  profile.listing.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Flexible(child: UiText('Patient')),
                    const SizedBox(width: 8),
                    Flexible(
                      child: PopupMenuButton<String>(
                        key: const Key('clinic-booking-patient'),
                        tooltip: uiCopy(context, 'Patient'),
                        onSelected: (id) => setState(() {
                          _patientId = id.isEmpty ? null : id;
                          _confirmed = false;
                        }),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: '',
                            child: UiText('Myself on this phone'),
                          ),
                          for (final m in store.familyMembers)
                            PopupMenuItem(
                              value: m.id,
                              child: UiText(store.memberPickerLabel(m)),
                            ),
                        ],
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 210),
                          child: UiText(
                            member == null
                                ? 'Myself on this phone'
                                : store.memberPickerLabel(member),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.secondary),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (contacts.length > 1)
                  DropdownButton<ClinicAppointmentContact>(
                    key: const Key('clinic-booking-contact'),
                    isExpanded: true,
                    value: contact,
                    onChanged: (value) => setState(() {
                      _contact = value;
                      _confirmed = false;
                      _date = null;
                      _time = null;
                    }),
                    items: [
                      for (final option in contacts)
                        DropdownMenuItem(
                          value: option,
                          child: Text(
                            option.clinicName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                if (contact != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (contacts.length == 1)
                        Text(
                          contact.clinicName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      if (contact.address.isNotEmpty) Text(contact.address),
                      const SizedBox(height: 6),
                      SelectableText(contact.phone),
                      FilledButton.icon(
                        key: const Key('clinic-booking-dial'),
                        onPressed: _openingPhone ? null : _dial,
                        icon: const Icon(Icons.phone_outlined, size: 18),
                        label: const UiText('Open phone dialer'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryRed,
                        ),
                      ),
                      const UiText(
                        'Ask the clinic to confirm the date and time.',
                      ),
                    ],
                  )
                else
                  const UiText('Phone number unavailable'),
              ],
            ),
            FormSection(
              header: 'Confirmed date and time',
              preserveHeaderCase: true,
              children: [
                TextButton.icon(
                  key: const Key('clinic-booking-date'),
                  onPressed: _chooseDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: _date == null
                      ? const UiText('Choose date')
                      : Text(
                          DateFormat.yMMMd(uiDateLocale(context))
                              .format(_date!),
                        ),
                ),
                TextButton.icon(
                  key: const Key('clinic-booking-time'),
                  onPressed: _chooseTime,
                  icon: const Icon(Icons.schedule),
                  label: _time == null
                      ? const UiText('Choose time')
                      : Text(_time!.format(context)),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: CheckboxListTile(
                    key: const Key('clinic-booking-confirmed'),
                    contentPadding: EdgeInsets.zero,
                    value: _confirmed,
                    onChanged: (value) =>
                        setState(() => _confirmed = value ?? false),
                    title: const UiText(
                      'The clinic confirmed this appointment',
                    ),
                  ),
                ),
                if (_openedFamily != null && _patientId != null)
                  Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      key: const Key('clinic-booking-share'),
                      contentPadding: EdgeInsets.zero,
                      value: _share,
                      onChanged: (value) =>
                          setState(() => _share = value ?? false),
                      title: const UiText('Share with this family'),
                    ),
                  ),
              ],
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: UiText(
                  error,
                  style: const TextStyle(color: AppColors.primaryRed),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton(
                key: const Key('clinic-booking-save'),
                onPressed: _date != null && _time != null && _confirmed
                    ? _save
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryRed,
                ),
                child: const UiText('Save appointment'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
