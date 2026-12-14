import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/platform/emergency_location.dart';
import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/motion.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/emergency_contact.dart';
import '../../store/app_store.dart';
import 'sos_state.dart';

Future<void> showEmergencyHelp(
  BuildContext context, {
  bool contactsOnly = false,
  String? dialContactId,
}) => showIosSheet(
  context,
  (_) =>
      EmergencySheet(contactsOnly: contactsOnly, dialContactId: dialContactId),
);

Future<void> showEmergencyContactEditor(
  BuildContext context, {
  EmergencyContact? contact,
}) => showIosSheet(context, (_) => _AddContactSheet(contact: contact));

/// EmergencyHelpView.swift:3-479: beacon, cancelable countdown, location and actions.
class EmergencySheet extends StatefulWidget {
  const EmergencySheet({
    super.key,
    this.locate,
    this.launcher,
    this.contactsOnly = false,
    this.dialContactId,
  });
  final Future<EmergencyLocation> Function()? locate;
  final Future<bool> Function(Uri)? launcher;
  final bool contactsOnly;
  final String? dialContactId;
  @override
  State<EmergencySheet> createState() => _EmergencySheetState();
}

class _EmergencySheetState extends State<EmergencySheet>
    with SingleTickerProviderStateMixin {
  final countdown = SosCountdown();
  Timer? timer;
  late final AppLifecycleListener lifecycle;
  late final AnimationController pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  EmergencyLocation location = const EmergencyLocation(
    LocationState.unavailable,
  );
  bool locating = false;
  String? status;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onInactive: _cancel);
    if (!widget.contactsOnly) _refresh();
    if (widget.dialContactId case final id?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        final store = context.read<AppStore>();
        final family = store.sync.familyCode;
        final contact = store.emergencyContacts
            .where((c) => c.id == id)
            .firstOrNull;
        if (contact == null) return;
        final phone = contact.phone;
        _confirmDial(
          phone,
          stillCurrent: () =>
              store.sync.familyCode == family &&
              store.emergencyContacts.any(
                (c) => c.id == id && c.phone == phone,
              ),
        );
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.contactsOnly && Motion.of(context)) {
      pulse.repeat(reverse: true);
    } else {
      pulse.stop();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    pulse.dispose();
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (locating) return;
    setState(() {
      locating = true;
      location = const EmergencyLocation(LocationState.unavailable);
    });
    EmergencyLocation result;
    try {
      result = await (widget.locate ?? EmergencyLocationService().load)();
    } catch (_) {
      result = const EmergencyLocation(LocationState.unavailable);
    }
    if (mounted) {
      setState(() {
        location = result;
        locating = false;
      });
    }
  }

  void _start() {
    timer?.cancel();
    Haptics.warning();
    setState(countdown.start);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final ready = countdown.tick();
      setState(() {});
      if (ready) {
        timer?.cancel();
        _dial('112');
      }
    });
  }

  void _cancel() {
    timer?.cancel();
    if (mounted) setState(countdown.cancel);
  }

  Future<void> _dial(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone.replaceAll(' ', ''));
    bool opened = false;
    try {
      opened = await (widget.launcher ?? launchUrl)(uri);
    } catch (_) {
      /* handled below */
    }
    if (mounted) {
      setState(
        () => status = opened
            ? 'Dialer opened. Complete the call in your phone app.'
            : 'Could not open the dialer. Number: $phone',
      );
    }
  }

  Future<void> _confirmDial(
    String phone, {
    bool Function()? stillCurrent,
  }) async {
    final confirmed = await showIosSheet<bool>(
      context,
      (ctx) => SizedBox(
        height: 250,
        child: IosSheetScaffold(
          title: 'Call $phone?',
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const UiText(
                  'This opens your phone dialer. You complete the call there.',
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: PillButton(
                        label: 'Cancel',
                        foreground: Palette.of(ctx).text,
                        background: Palette.of(ctx).card,
                        onTap: () => Navigator.pop(ctx, false),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: PillButton(
                        label: 'Open dialer',
                        foreground: Colors.white,
                        background: AppColors.primaryRed,
                        onTap: () => Navigator.pop(ctx, true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true && mounted && stillCurrent?.call() != false) {
      await _dial(phone);
    }
  }

  Future<void> _sms() async {
    final store = context.read<AppStore>();
    final body = emergencySmsBody(
      name: store.userName,
      bloodGroup: store.userBloodGroup,
      location: location.available
          ? location.coordinates
          : 'Location unavailable',
      mapsUrl: location.mapsUrl,
    );
    bool opened = false;
    try {
      opened = await (widget.launcher ?? launchUrl)(emergencySmsUri(body));
    } catch (_) {
      /* show draft instead */
    }
    if (!mounted) return;
    setState(
      () => status = opened
          ? 'Messaging app opened. Review the draft and send it there.'
          : 'Messaging app unavailable. Nothing was sent.',
    );
    if (!opened) {
      showIosSheet(
        context,
        (ctx) => SizedBox(
          height: 420,
          child: IosSheetScaffold(
            title: 'SMS draft',
            leading: SheetPillButton(
              label: 'Close',
              onTap: () => Navigator.pop(ctx),
            ),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SelectableText(body),
                const SizedBox(height: 16),
                PillButton(
                  label: 'Copy draft',
                  foreground: Colors.white,
                  background: AppColors.cyberCyan,
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: body));
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }
  }

  List<Widget> _contactRows(AppStore store, Palette p) => [
    Row(
      children: [
        const Expanded(
          child: UiText(
            'Emergency Contacts',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
          ),
        ),
        UiText(
          '${store.emergencyContacts.length} saved',
          style: mono(12, FontWeight.bold, AppColors.neonGreen),
        ),
      ],
    ),
    const SizedBox(height: 12),
    if (store.emergencyContacts.isEmpty)
      UiText(
        'No emergency contacts saved.',
        style: TextStyle(color: p.secondary),
      ),
    for (final contact in store.emergencyContacts)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: GestureDetector(
          onLongPress: () => _removeContact(contact.id, contact.name),
          child: _GlassRow(
            title: contact.name,
            subtitle:
                '${contact.relationship} • ${contact.phone}${contact.isPrimary ? ' • Primary' : ''}',
            trailing: CircleAction(
              label: 'Call ${contact.name}',
              icon: Icons.phone,
              color: AppColors.neonGreen,
              foreground: Colors.white,
              onTap: () => _confirmDial(contact.phone),
            ),
          ),
        ),
      ),
    PillButton(
      label: 'Add emergency contact',
      icon: Icons.person_add_alt,
      foreground: AppColors.primaryRed,
      background: AppColors.primaryRed.withValues(alpha: .12),
      onTap: () => showEmergencyContactEditor(context),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    if (widget.contactsOnly) {
      return SizedBox(
        height: MediaQuery.sizeOf(context).height * .94,
        child: IosSheetScaffold(
          title: 'Emergency Contacts',
          trailing: SheetPillButton(
            label: 'Done',
            bold: true,
            onTap: () => Navigator.pop(context),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
            children: [
              if (status != null)
                Semantics(
                  liveRegion: true,
                  child: UiText(status!, key: const Key('sos-status')),
                ),
              ..._contactRows(store, p),
            ],
          ),
        ),
      );
    }
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .94,
      child: Stack(
        children: [
          IosSheetScaffold(
            title: store.tr('Emergency Help'),
            trailing: SheetPillButton(
              label: 'Done',
              bold: true,
              onTap: () {
                _cancel();
                Navigator.pop(context);
              },
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              children: [
                Center(
                  child: UiText(
                    '● EMERGENCY HELP',
                    style: mono(11, FontWeight.w900, AppColors.primaryRed),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: UiText(
                    store.tr('When every second counts'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: p.secondary,
                    ),
                  ),
                ),
                SizedBox(
                  height: 220,
                  child: Center(
                    child: AnimatedBuilder(
                      animation: pulse,
                      builder: (_, child) => Stack(
                        alignment: Alignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Transform.scale(
                              scale: 1 + pulse.value * .06,
                              child: Container(
                                width: 170.0 + i * 36,
                                height: 170.0 + i * 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.primaryRed.withValues(
                                      alpha: .18 - i * .05,
                                    ),
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          Semantics(
                            button: true,
                            label: 'Start SOS countdown',
                            child: GestureDetector(
                              key: const Key('sos-start'),
                              onTap: _start,
                              child: Container(
                                width: 136,
                                height: 136,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: AppColors.heroRedGradient,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: .4),
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primaryRed.withValues(
                                        alpha: .4,
                                      ),
                                      blurRadius: 24,
                                      spreadRadius: 12,
                                    ),
                                  ],
                                ),
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.warning_rounded,
                                      color: Colors.white,
                                      size: 25,
                                    ),
                                    UiText(
                                      'SOS',
                                      style: TextStyle(
                                        fontSize: 38,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Center(
                  child: UiText(
                    'Tap to open emergency dialer',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 6),
                UiText(
                  'Countdown opens dialer; SMS is a separate action.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: p.secondary),
                ),
                const SizedBox(height: 20),
                _GlassRow(
                  icon: Icons.my_location,
                  color: AppColors.cyberCyan,
                  title: 'DEVICE LOCATION',
                  subtitle: locating
                      ? 'Requesting location…'
                      : location.description,
                  detail: locating
                      ? 'Waiting for permission or a position'
                      : location.available
                      ? location.coordinates
                      : 'Refresh to request coordinates',
                  trailing: CircleAction(
                    label: 'Refresh location',
                    icon: Icons.refresh,
                    color: AppColors.cyberCyan.withValues(alpha: .12),
                    foreground: AppColors.cyberCyan,
                    onTap: _refresh,
                  ),
                ),
                const SizedBox(height: 20),
                _GlassRow(
                  icon: Icons.phone,
                  color: AppColors.primaryRed,
                  title: store.tr('Call Emergency'),
                  subtitle: 'Emergency numbers: 112 / 108',
                  onTap: () => _confirmDial('112'),
                ),
                const SizedBox(height: 14),
                _GlassRow(
                  icon: Icons.send,
                  color: AppColors.cyberCyan,
                  title: 'Share Location',
                  subtitle: 'Compose location + Medical ID SMS',
                  onTap: _sms,
                ),
                const SizedBox(height: 14),
                _GlassRow(
                  icon: Icons.add,
                  color: AppColors.quantumPurple,
                  title: store.tr('Medical Info'),
                  subtitle:
                      'Blood ${store.bloodGroupLabel} • ${store.medicines.length} medicines',
                  onTap: () =>
                      showIosSheet(context, (_) => const MedicalInfoSheet()),
                ),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Semantics(
                      liveRegion: true,
                      child: UiText(
                        status!,
                        key: const Key('sos-status'),
                        style: TextStyle(color: p.text),
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                ..._contactRows(store, p),
              ],
            ),
          ),
          if (countdown.phase == SosPhase.counting)
            Positioned.fill(
              child: ColoredBox(
                color: Palette.dark.screen.withValues(alpha: .94),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UiText(
                          'OPENING EMERGENCY DIALER',
                          textAlign: TextAlign.center,
                          style: mono(
                            14,
                            FontWeight.bold,
                            AppColors.primaryRed,
                          ),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: 160,
                          height: 160,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: CircularProgressIndicator(
                                  value: countdown.remaining / 5,
                                  strokeWidth: 8,
                                  color: AppColors.primaryRed,
                                  backgroundColor: AppColors.primaryRed
                                      .withValues(alpha: .3),
                                ),
                              ),
                              UiText(
                                '${countdown.remaining}',
                                key: const Key('sos-seconds'),
                                style: TextStyle(
                                  fontSize: 72,
                                  fontWeight: FontWeight.w900,
                                  color: Palette.dark.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        UiText(
                          'The dialer for 112 opens in ${countdown.remaining} seconds. No message is sent.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Palette.dark.text),
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: PillButton(
                                label: 'CANCEL',
                                foreground: p.text,
                                background: p.card,
                                onTap: _cancel,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: PillButton(
                                label: 'OPEN NOW',
                                foreground: Colors.white,
                                background: AppColors.primaryRed,
                                onTap: () {
                                  timer?.cancel();
                                  if (countdown.finishNow()) {
                                    setState(() {});
                                    _dial('112');
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _removeContact(String id, String name) async {
    await showIosSheet(
      context,
      (ctx) => SizedBox(
        height: 230,
        child: IosSheetScaffold(
          title: 'Remove contact?',
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                UiText(name),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: PillButton(
                        label: 'Cancel',
                        foreground: Palette.of(ctx).text,
                        onTap: () => Navigator.pop(ctx),
                      ),
                    ),
                    Expanded(
                      child: PillButton(
                        label: 'Remove',
                        foreground: AppColors.primaryRed,
                        onTap: () {
                          context.read<AppStore>().deleteEmergencyContact(id);
                          Navigator.pop(ctx);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassRow extends StatelessWidget {
  const _GlassRow({
    required this.title,
    required this.subtitle,
    this.detail,
    this.icon,
    this.color = AppColors.primaryRed,
    this.onTap,
    this.trailing,
  });
  final String title, subtitle;
  final String? detail;
  final IconData? icon;
  final Color color;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: liquidGlassDecoration(
            dark: p.isDark,
            radius: 18,
            elevation: 3,
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                CircleAvatar(
                  radius: 23,
                  backgroundColor: color.withValues(alpha: .16),
                  child: Icon(icon, color: color, size: 23),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      title,
                      style: TextStyle(
                        fontSize: detail == null ? 17 : 10,
                        fontWeight: FontWeight.w900,
                        color: detail == null ? p.text : color,
                      ),
                    ),
                    const SizedBox(height: 3),
                    UiText(
                      subtitle,
                      style: TextStyle(fontSize: 13, color: p.secondary),
                    ),
                    if (detail != null)
                      UiText(
                        detail!,
                        style: mono(11, FontWeight.w500, p.secondary),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (onTap != null)
                Icon(Icons.arrow_outward, color: color, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// MedicalInfoSheetView (EmergencyHelpView.swift:483-549), user-entered information only.
class MedicalInfoSheet extends StatelessWidget {
  const MedicalInfoSheet({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppStore>();
    final p = Palette.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .9,
      child: IosSheetScaffold(
        title: 'Medical Info',
        trailing: SheetPillButton(
          label: 'Done',
          onTap: () => Navigator.pop(context),
        ),
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
              child: UiText(
                'User-entered information (medical review)',
                style: TextStyle(color: p.secondary, fontSize: 12),
              ),
            ),
            FormSection(
              header: 'Emergency Health ID',
              children: [
                for (final item in [
                  ('Full Name', s.userName),
                  ('Blood Group', s.bloodGroupLabel),
                  ('Known Allergies', s.allergiesLabel),
                  ('Emergency Notes', s.emergencyNotes),
                ])
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: UiText(item.$1)),
                      Expanded(
                        child: UiText(
                          item.$2,
                          textAlign: TextAlign.right,
                          style: TextStyle(color: p.secondary),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            FormSection(
              header: 'Medicines & Dosages',
              children: [
                for (final med in s.medicines)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              medicineText(context, med.name),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            UiText(
                              '${med.doseDescription} • Stock: ${med.stockCount}',
                              style: TextStyle(
                                color: p.secondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      UiText(
                        med.dosage,
                        style: mono(14, FontWeight.bold, AppColors.primaryRed),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddContactSheet extends StatefulWidget {
  const _AddContactSheet({this.contact});
  final EmergencyContact? contact;
  @override
  State<_AddContactSheet> createState() => _AddContactSheetState();
}

class _AddContactSheetState extends State<_AddContactSheet> {
  late final name = TextEditingController(text: widget.contact?.name),
      relation = TextEditingController(text: widget.contact?.relationship),
      phone = TextEditingController(text: widget.contact?.phone);
  bool invalid = false;
  late final _family = context.read<AppStore>().sync.familyCode;
  @override
  void dispose() {
    name.dispose();
    relation.dispose();
    phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final family = _family;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: IosSheetScaffold(
        title: 'Emergency Contact',
        leading: SheetPillButton(
          label: 'Cancel',
          onTap: () => Navigator.pop(context),
        ),
        trailing: SheetPillButton(
          label: 'Save',
          color: AppColors.primaryRed,
          onTap: () {
            if (name.text.trim().isEmpty ||
                !RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(phone.text.trim()) ||
                phone.text.replaceAll(RegExp(r'\D'), '').length < 7) {
              setState(() => invalid = true);
              return;
            }
            final store = context.read<AppStore>();
            if (store.sync.familyCode != family) {
              Navigator.pop(context);
              return;
            }
            if (widget.contact case final contact?) {
              store.updateEmergencyContact(
                contact.id,
                name: name.text.trim(),
                relationship: relation.text.trim(),
                phone: phone.text.trim(),
              );
            } else {
              store.addEmergencyContact(
                name: name.text.trim(),
                relationship: relation.text.trim(),
                phone: phone.text.trim(),
              );
            }
            Navigator.pop(context);
          },
        ),
        child: ListView(
          children: [
            FormSection(
              header: 'Contact Details',
              children: [
                for (final item in [
                  (name, 'Name'),
                  (relation, 'Relationship'),
                  (phone, 'Phone Number'),
                ])
                  TextField(
                    controller: item.$1,
                    keyboardType: item.$1 == phone
                        ? TextInputType.phone
                        : TextInputType.text,
                    decoration: InputDecoration(
                      hintText: uiCopy(context, item.$2),
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
              ],
            ),
            if (invalid)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 32),
                child: UiText(
                  'Enter a name and valid phone number.',
                  style: TextStyle(color: AppColors.primaryRed),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
