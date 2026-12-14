import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/sync/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/clinic_booking.dart';
import '../../store/app_store.dart';
import 'doctor_directory_api.dart';

class ClinicBookings extends StatefulWidget {
  const ClinicBookings({super.key, this.initialPatient});

  final String? initialPatient;

  @override
  State<ClinicBookings> createState() => _ClinicBookingsState();
}

class _ClinicBookingsState extends State<ClinicBookings> {
  late String? _filter = widget.initialPatient;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final records = store.clinicBookings;
    final members = store.familyMembers.where(
      (member) =>
          member.id == _filter ||
          records.any((record) => record.patientId == member.id),
    );
    final showPersonal =
        _filter == '' || records.any((record) => record.patientId == null);
    final filtered = members
        .where((member) => member.id == _filter)
        .firstOrNull;
    final personal = _filter == '' && showPersonal;
    final filter = personal ? '' : filtered?.id;
    final visible = filter == null
        ? records
        : records.where((record) => (record.patientId ?? '') == filter);
    final p = Palette.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (members.isNotEmpty || showPersonal)
          PopupMenuButton<String?>(
            key: const Key('clinic-bookings-filter'),
            tooltip: uiCopy(context, 'Patient'),
            onSelected: (value) => setState(() => _filter = value),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'all', child: UiText('All patients')),
              if (showPersonal)
                const PopupMenuItem(
                  value: '',
                  child: UiText('Myself on this phone'),
                ),
              for (final member in members)
                PopupMenuItem(
                  value: member.id,
                  child: UiText(store.memberPickerLabel(member)),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.person_outline, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: UiText(
                      personal
                          ? 'Myself on this phone'
                          : (filtered == null
                                ? 'All patients'
                                : store.memberPickerLabel(filtered)),
                    ),
                  ),
                  const Icon(Icons.expand_more, size: 18),
                ],
              ),
            ),
          ),
        if (store.sync.state == SyncState.offline &&
            store.sync.familyCode != null)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: UiText('Family Sync is offline'),
          ),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 38, 32, 0),
            child: Column(
              children: [
                Icon(Icons.event_busy, size: 40, color: p.secondary),
                const SizedBox(height: 12),
                const UiText(
                  'No clinic appointments',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                UiText(
                  'Appointments you save after speaking with a clinic appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.secondary),
                ),
              ],
            ),
          ),
        for (final record in visible)
          Padding(
            key: ObjectKey(record),
            padding: const EdgeInsets.only(top: 10),
            child: _ClinicBookingCard(booking: record),
          ),
      ],
    );
  }
}

class _ClinicBookingCard extends StatefulWidget {
  const _ClinicBookingCard({required this.booking});

  final ClinicBooking booking;

  @override
  State<_ClinicBookingCard> createState() => _ClinicBookingCardState();
}

class _ClinicBookingCardState extends State<_ClinicBookingCard> {
  String? _language;
  Future<DoctorProfile>? _profile;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final language = Localizations.localeOf(context).languageCode;
    if (widget.booking.doctorName.isEmpty && _language != language) {
      _language = language;
      final api = context.read<ApiClient>();
      _profile = DoctorDirectoryApi(api)
          .profile(widget.booking.placeId, language);
    }
  }

  Future<void> _remove() async {
    final store = context.read<AppStore>();
    final booking = widget.booking;
    final shared = store.isFamilyClinicBooking(booking);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const UiText('Remove appointment?'),
        content: UiText(
          shared
              ? 'This removes the saved appointment from the family. Call the clinic to cancel or reschedule.'
              : 'This removes the saved appointment from this phone. Call the clinic to cancel or reschedule.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const UiText('Keep appointment'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const UiText('Remove'),
          ),
        ],
      ),
    );
    if (mounted && confirm == true) store.removeClinicBooking(booking);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final b = widget.booking;
    final patient = store.familyMembers
        .where((member) => member.id == b.patientId)
        .firstOrNull;
    final day = DateFormat.yMMMEd(uiDateLocale(context)).format(b.startsAt);
    final time = TimeOfDay.fromDateTime(b.startsAt).format(context);
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.card,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<DoctorProfile>(
            future: _profile,
            builder: (context, snapshot) {
              final profile = snapshot.data;
              final name = profile?.listing.name ?? b.doctorName;
              final clinic =
                  profile?.appointmentContacts
                      .where((c) => c.id == b.contactId)
                      .firstOrNull
                      ?.clinicName ??
                  b.clinicName;
              const title = TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.isEmpty)
                    const UiText('Clinic appointment', style: title)
                  else
                    Text(name, style: title),
                  if (clinic.isNotEmpty && clinic != name) Text(clinic),
                  if (profile != null && !profile.listing.isOpenStreetMap)
                    const Text('Google Maps', style: TextStyle(fontSize: 12)),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          Text(
            '$day · $time',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          UiText(
            patient == null
                ? (b.patientId == null
                      ? 'Myself on this phone'
                      : 'Profile unavailable')
                : store.memberPickerLabel(patient),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: UiText(
                  store.isFamilyClinicBooking(b)
                      ? 'Family Sync'
                      : 'Saved on this phone',
                  style: TextStyle(color: p.secondary, fontSize: 12),
                ),
              ),
              IconButton(
                key: ValueKey('clinic-booking-remove-${b.id}'),
                tooltip: uiCopy(context, 'Remove appointment'),
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: _remove,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
