import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/pill_button.dart';
import '../../models/family_member.dart';
import '../../store/app_store.dart';
import 'family_photo.dart';
import 'family_sync_sheet.dart';

Future<void> showFamilyMemberProfile(
  BuildContext context,
  String id, {
  bool pickPhotoOnOpen = false,
  Future<bool> Function(Uri)? launcher,
}) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _MemberProfile(
        id: id,
        launcher: launcher,
        pickPhotoOnOpen: pickPhotoOnOpen,
      ),
    ),
  );
}

Future<void> showFamilyMemberEditor(
  BuildContext context, {
  FamilyMember? member,
}) async {
  await showIosSheet<void>(context, (_) => _MemberSheet(member: member));
}

InputDecoration _plainInput(BuildContext context, String hint) =>
    InputDecoration(
      hintText: uiCopy(context, hint),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      isDense: true,
      contentPadding: EdgeInsets.zero,
    );

class _RelationPicker extends StatelessWidget {
  const _RelationPicker({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final r in [
        'Mother',
        'Father',
        'Spouse',
        'Child',
        'Grandparent',
        'Brother',
        'Sister',
        'Guardian',
      ])
        PopupMenuItem(value: r, child: UiText(r)),
    ],
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        UiText(
          value,
          style: TextStyle(fontSize: 17, color: Palette.of(context).secondary),
        ),
        const SizedBox(width: 4),
        Icon(Icons.unfold_more, size: 18, color: Palette.of(context).secondary),
      ],
    ),
  );
}

/// Family list (Views/FamilySyncView.swift:3-204).
class FamilyScreen extends StatelessWidget {
  const FamilyScreen({super.key, this.launcher});
  final Future<bool> Function(Uri)? launcher;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final own = store.thisPhoneProfile;
    final profiles = [
      ?own,
      ...store.familyMembers.where((member) => member.id != own?.id),
    ];
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                PillButton(
                  label: 'Profile',
                  icon: Icons.chevron_left,
                  foreground: AppColors.primaryRed,
                  background: AppColors.primaryRed.withValues(alpha: .12),
                  onTap: () => store.selectedTab = 6,
                ),
                const SizedBox(width: 8),
                PillButton(
                  key: const Key('family-setup'),
                  label: 'Family Sync',
                  icon: Icons.devices,
                  foreground: AppColors.cyberCyan,
                  background: AppColors.cyberCyan.withValues(alpha: .15),
                  onTap: () =>
                      showIosSheet(context, (_) => const FamilySyncSheet()),
                ),
                const SizedBox(width: 8),
                PillButton(
                  label: 'Add',
                  icon: Icons.person_add_alt_1,
                  foreground: Colors.white,
                  gradient: AppColors.heroRedGradient,
                  onTap: () => showFamilyMemberEditor(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Flexible(
                child: UiText(
                  store.tr('Family Members'),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: AppColors.cyberCyan,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          UiText(
            store.tr('Connect. Care. Together.'),
            style: TextStyle(color: p.secondary),
          ),
          const SizedBox(height: 22),
          const FamilySyncCard(),
          for (final member in profiles) ...[
            Container(
              key: ValueKey('family-profile-${member.id}'),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: liquidGlassDecoration(dark: p.isDark, elevation: 2),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showFamilyMemberProfile(
                  context,
                  member.id,
                  launcher: launcher,
                ),
                onLongPress: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const UiText('Remove member?'),
                    content: UiText(store.memberLabel(member)),
                    actions: [
                      PillButton(
                        label: 'Cancel',
                        foreground: p.text,
                        background: p.card,
                        onTap: () => Navigator.pop(ctx),
                      ),
                      PillButton(
                        label: 'Remove',
                        foreground: AppColors.primaryRed,
                        background: p.card,
                        onTap: () {
                          store.deleteFamilyMember(member.id);
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      FamilyPhoto(
                        member: member,
                        size: 40,
                        fallback: CircleAvatar(
                          backgroundColor: AppColors.fromHex(
                            member.avatarColorHex,
                          ).withValues(alpha: .18),
                          child: Icon(
                            Icons.account_circle,
                            color: AppColors.fromHex(member.avatarColorHex),
                            size: 30,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            UiText(
                              store.memberLabel(member),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            UiText(
                              member.subtitle,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (member.phoneNumber.isNotEmpty)
                        CircleAction(
                          label: 'Call ${member.name}',
                          color: AppColors.neonGreen,
                          foreground: Colors.white,
                          icon: Icons.phone,
                          onTap: () => _contact(
                            context,
                            'tel',
                            member.phoneNumber,
                            launcher,
                          ),
                        ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.neonGreen.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: UiText(
                          '${store.profileMedicines(member.id).length} meds',
                          style: const TextStyle(
                            color: AppColors.neonGreen,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
            ),
          ],
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.neonGreen.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppColors.neonGreen.withValues(alpha: .3),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.neonGreen.withValues(alpha: .18),
                  child: const Icon(
                    Icons.verified_user,
                    color: AppColors.neonGreen,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const UiText(
                        'Family members',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      UiText(
                        'Saved on this device',
                        style: TextStyle(color: p.secondary, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _contact(
  BuildContext context,
  String scheme,
  String phone,
  Future<bool> Function(Uri)? launcher,
) async {
  final uri = Uri(scheme: scheme, path: phone.replaceAll(' ', ''));
  try {
    if (await (launcher ?? launchUrl)(uri)) return;
  } catch (_) {
    /* Show a fallback below. */
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: UiText('Unable to open $scheme for $phone')),
    );
  }
}

/// Family member profile (Views/FamilyMemberProfileView.swift:3-210).
class _MemberProfile extends StatefulWidget {
  const _MemberProfile({
    required this.id,
    this.launcher,
    this.pickPhotoOnOpen = false,
  });
  final String id;
  final Future<bool> Function(Uri)? launcher;
  final bool pickPhotoOnOpen;
  @override
  State<_MemberProfile> createState() => _MemberProfileState();
}

class _MemberProfileState extends State<_MemberProfile> {
  bool meds = false;
  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final matches = store.familyMembers.where((m) => m.id == widget.id);
    if (matches.isEmpty) {
      return const Scaffold(body: Center(child: UiText('Member removed')));
    }
    final m = matches.first;
    final memberMeds = store.profileMedicines(m.id);
    return Scaffold(
      appBar: AppBar(title: const UiText('Family Member')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: FamilyPhoto(
              member: m,
              size: 90,
              fallback: CircleAvatar(
                radius: 45,
                backgroundColor: AppColors.fromHex(m.avatarColorHex),
                child: const Icon(Icons.person, color: Colors.white, size: 46),
              ),
            ),
          ),
          const SizedBox(height: 12),
          UiText(
            context.read<AppStore>().memberLabel(m),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          ),
          UiText(m.subtitle, textAlign: TextAlign.center),
          UiText(m.phoneNumber, textAlign: TextAlign.center),
          ProfilePhotoAction(member: m, pickOnOpen: widget.pickPhotoOnOpen),
          if (store.sync.familyCode != null && !store.hasLinkedProfile)
            Align(
              child: TextButton(
                onPressed: () => store.linkThisPhoneProfile(m),
                child: const UiText('Use this profile'),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PillButton(
                label: 'Call',
                icon: Icons.phone,
                foreground: Colors.white,
                background: AppColors.neonGreen,
                onTap: () =>
                    _contact(context, 'tel', m.phoneNumber, widget.launcher),
              ),
              const SizedBox(width: 16),
              PillButton(
                label: 'Message',
                icon: Icons.message,
                foreground: Colors.white,
                background: AppColors.cyberCyan,
                onTap: () =>
                    _contact(context, 'sms', m.phoneNumber, widget.launcher),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: 'Health Telemetry',
                  foreground: Palette.of(context).text,
                  background: !meds
                      ? Palette.of(context).card
                      : Palette.of(context).screen,
                  onTap: () => setState(() => meds = false),
                ),
              ),
              Expanded(
                child: PillButton(
                  label: 'Medications',
                  foreground: Palette.of(context).text,
                  background: meds
                      ? Palette.of(context).card
                      : Palette.of(context).screen,
                  onTap: () => setState(() => meds = true),
                ),
              ),
            ],
          ),
          if (meds) ...[
            if (memberMeds.isEmpty)
              const UiText('No specific medications assigned to this member.'),
            for (final med in memberMeds)
              _ProfileRow(
                title: medicineText(context, med.name),
                subtitle: med.doseDescription,
                trailing: '${med.stockCount} left',
              ),
          ] else ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: UiText(
                'Example readings only — not this member’s measurements',
              ),
            ),
            for (final item in [
              ('Blood Pressure', '118/76 mmHg', 'Optimal'),
              ('Heart Rate', '74 bpm', 'Normal'),
              ('Blood Sugar', '92 mg/dL', 'Normal'),
            ])
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: liquidGlassDecoration(
                  dark: Palette.of(context).isDark,
                ),
                child: _ProfileRow(
                  title: item.$1,
                  subtitle: item.$2,
                  trailing: '${item.$3} (demo)',
                ),
              ),
            _ProfileRow(
              title: 'Primary Condition',
              subtitle: m.primaryCondition,
            ),
            _ProfileRow(
              title: 'Clinical Notes',
              subtitle: m.notes.isEmpty
                  ? 'No special precautions registered'
                  : m.notes,
            ),
          ],
          PillButton(
            label: 'Edit Profile',
            foreground: Colors.white,
            gradient: AppColors.heroRedGradient,
            onTap: () => showFamilyMemberEditor(context, member: m),
          ),
        ],
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.title,
    required this.subtitle,
    this.trailing,
  });
  final String title, subtitle;
  final String? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiText(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              UiText(subtitle),
            ],
          ),
        ),
        if (trailing != null)
          UiText(
            trailing!,
            style: TextStyle(color: Palette.of(context).secondary),
          ),
      ],
    ),
  );
}

/// Add/edit forms (FamilySyncView.swift:207-275; FamilyMemberProfileView.swift:259-310).
class _MemberSheet extends StatefulWidget {
  const _MemberSheet({this.member});
  final FamilyMember? member;
  @override
  State<_MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends State<_MemberSheet> {
  late final name = TextEditingController(text: widget.member?.name ?? '');
  late final age = TextEditingController(text: '${widget.member?.age ?? 45}');
  late final phone = TextEditingController(
    text: widget.member?.phoneNumber ?? '+91 98765 43210',
  );
  late final condition = TextEditingController(
    text: widget.member?.primaryCondition ?? 'General Wellness',
  );
  late final notes = TextEditingController(text: widget.member?.notes ?? '');
  String relation = 'Mother';
  bool submitted = false;
  @override
  void dispose() {
    name.dispose();
    age.dispose();
    phone.dispose();
    condition.dispose();
    notes.dispose();
    super.dispose();
  }

  Widget _validation(String text) => UiText(
    text,
    style: const TextStyle(color: AppColors.primaryRed, fontSize: 13),
  );
  Widget _memberInput(
    TextEditingController controller,
    String hint,
    String fieldKey, {
    TextInputType? keyboard,
  }) => TextField(
    key: Key(fieldKey),
    controller: controller,
    keyboardType: keyboard,
    style: TextStyle(fontSize: 17, color: Palette.of(context).text),
    decoration: _plainInput(context, hint),
  );
  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .9,
    child: IosSheetScaffold(
      title: widget.member == null ? 'Add Family Member' : 'Edit Profile',
      leading: SheetPillButton(
        label: 'Cancel',
        onTap: () => Navigator.pop(context),
      ),
      trailing: SheetPillButton(
        label: 'Save',
        color: AppColors.primaryRed,
        onTap: () {
          final a = int.tryParse(age.text);
          setState(() => submitted = true);
          if (name.text.trim().isEmpty ||
              a == null ||
              a < 0 ||
              a > 120 ||
              !RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(phone.text.trim()) ||
              phone.text.replaceAll(RegExp(r'\D'), '').length < 7) {
            return;
          }
          final store = context.read<AppStore>();
          final m = widget.member;
          if (m == null) {
            store.addFamilyMember(
              name: name.text.trim(),
              relation: relation,
              age: a,
              condition: condition.text,
              phone: phone.text,
            );
          } else {
            final current = store.familyMembers
                .where((person) => person.id == m.id)
                .firstOrNull;
            if (current == null) return;
            store.updateFamilyMember(
              FamilyMember.fromJson(current.toJson())
                ..name = name.text.trim()
                ..phoneNumber = phone.text
                ..primaryCondition = condition.text
                ..notes = notes.text,
            );
          }
          Navigator.pop(context);
        },
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          FormSection(
            header: 'Personal Details',
            preserveHeaderCase: true,
            radius: 24,
            headerStyle: mono(
              12,
              FontWeight.bold,
              Palette.of(context).secondary,
            ),
            children: [
              _memberInput(name, 'Full Name', 'member-name'),
              if (widget.member == null) ...[
                Row(
                  children: [
                    const Expanded(child: UiText('Relationship')),
                    _RelationPicker(
                      value: relation,
                      onChanged: (v) => setState(() => relation = v),
                    ),
                  ],
                ),
                _memberInput(
                  age,
                  'Age',
                  'member-age',
                  keyboard: TextInputType.number,
                ),
              ],
              _memberInput(
                phone,
                'Phone Number',
                'member-phone',
                keyboard: TextInputType.phone,
              ),
            ],
          ),
          if (submitted)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.text.trim().isEmpty) _validation('Enter a name'),
                  if (int.tryParse(age.text) == null ||
                      (int.tryParse(age.text) ?? -1) < 0 ||
                      (int.tryParse(age.text) ?? 121) > 120)
                    _validation('Enter an age from 0 to 120'),
                  if (!RegExp(r'^\+?[0-9 ()-]{7,20}$')
                          .hasMatch(phone.text.trim()) ||
                      phone.text.replaceAll(RegExp(r'\D'), '').length < 7)
                    _validation('Enter a valid phone number'),
                ],
              ),
            ),
          FormSection(
            header: 'Medical Conditions & Profile',
            preserveHeaderCase: true,
            radius: 24,
            headerStyle: mono(
              12,
              FontWeight.bold,
              Palette.of(context).secondary,
            ),
            children: [
              _memberInput(condition, 'Primary Condition', 'member-condition'),
              if (widget.member != null)
                _memberInput(notes, 'Medical Notes', 'member-notes'),
            ],
          ),
        ],
      ),
    ),
  );
}
