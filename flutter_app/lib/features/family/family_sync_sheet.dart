import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/sync/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../store/app_store.dart';
import 'family_invite_dialog.dart';

/// The card on the Family screen: whether this phone shares with a family, and a way into the sheet.
class FamilySyncCard extends StatelessWidget {
  const FamilySyncCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final sync = store.sync;
    final code = sync.familyCode;
    final (String title, String subtitle, Color color) = switch (sync.state) {
      SyncState.live => (
        'Family sync is on',
        'Code ${formatFamilyCode(code!)}',
        AppColors.neonGreen,
      ),
      SyncState.connecting => (
        'Family sync',
        'Connecting...',
        AppColors.cyberCyan,
      ),
      SyncState.offline => (
        'Family sync is offline',
        'Changes are kept and sent when you are back online',
        AppColors.electricAmber,
      ),
      SyncState.off => (
        'Family sync',
        'Share medicines and doses with your family',
        AppColors.cyberCyan,
      ),
    };
    return GestureDetector(
      key: const Key('family-sync-card'),
      behavior: HitTestBehavior.opaque,
      onTap: () => showIosSheet(context, (_) => const FamilySyncSheet()),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: liquidGlassDecoration(dark: p.isDark, elevation: 2),
        child: Row(
          children: [
            Icon(Icons.sync, color: color, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  UiText(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: p.secondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: p.secondary),
          ],
        ),
      ),
    );
  }
}

/// Create a family and share the code, or join one with a code from the other phone.
class FamilySyncSheet extends StatefulWidget {
  const FamilySyncSheet({
    super.key,
    this.entry = FamilySyncEntry.view,
    this.inviteCode,
  });

  final FamilySyncEntry entry;
  final String? inviteCode;

  @override
  State<FamilySyncSheet> createState() => _FamilySyncSheetState();
}

class _FamilySyncSheetState extends State<FamilySyncSheet> {
  late final _code = TextEditingController(text: widget.inviteCode);
  late final _name = TextEditingController(
    text: context.read<AppStore>().userName,
  );
  bool _busy = false;
  bool _joining = false;
  late bool _legacyCode;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _joining = widget.entry == FamilySyncEntry.join;
    _legacyCode =
        !AppConfig.backendNext ||
        normalizeFamilyCode(widget.inviteCode ?? '') != null;
    _confirmLeave = widget.entry == FamilySyncEntry.leave;
    if (widget.entry != FamilySyncEntry.create &&
        (widget.entry != FamilySyncEntry.join || widget.inviteCode == null)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final store = context.read<AppStore>();
      if (widget.entry == FamilySyncEntry.create) {
        _create(store);
      } else {
        _join(store);
      }
    });
  }

  static const _joinNotice =
      "Enter the 8-character code from the other phone. This phone's medicines, "
      "doses, family members and emergency contacts will be replaced by the family's.";
  static const _shortJoinNotice =
      "Enter the 6-digit invite. After approval, this phone's shared records "
      "will be replaced by the family's.";

  Future<void> _join(AppStore store) async {
    if (_busy || store.sync.familyCode != null) return;
    final code = _legacyCode ? normalizeFamilyCode(_code.text) : null;
    final invite = _legacyCode ? null : shortFamilyCode(_code.text);
    final name = _name.text.trim();
    if ((code == null && invite == null) || name.isEmpty) {
      setState(
        () => _error = name.isEmpty
            ? 'Enter your name so the family knows who you are.'
            : _legacyCode
            ? 'That is not a valid code. It has 8 letters and numbers.'
            : 'Enter a valid 6-digit invite.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    var linkMatching =
        store.userPhone.replaceAll(RegExp(r'\D'), '').length >= 10;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) => AlertDialog(
          title: const UiText('Join a family'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UiText(invite == null ? _joinNotice : _shortJoinNotice),
                _dietNote(Palette.of(dialog)),
                const SizedBox(height: 12),
                for (final entry in {
                  'Medicines & Dosages': store.medicines.length,
                  "Today's Schedule": store.todaySchedule.length,
                  'Family members': store.familyMembers.length,
                  'Emergency Contacts': store.emergencyContacts.length,
                }.entries)
                  Text('${uiCopy(dialog, entry.key)} - ${entry.value}'),
                if (store.userPhone.replaceAll(RegExp(r'\D'), '').length >= 10)
                  CheckboxListTile(
                    key: const Key('link-matching-family-profile'),
                    contentPadding: EdgeInsets.zero,
                    title: const UiText(
                      'Use my existing profile if name and phone match',
                    ),
                    value: linkMatching,
                    onChanged: (value) =>
                        update(() => linkMatching = value ?? false),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const UiText('Cancel'),
            ),
            TextButton(
              key: const Key('confirm-family-join'),
              onPressed: () => Navigator.pop(dialog, true),
              child: const UiText('Join family'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true || store.sync.familyCode != null) return;
    await _run(() async {
      final family = code ?? await showFamilyInvite(context, invite: invite);
      if (mounted && family != null && store.sync.familyCode == null) {
        await store.joinFamily(
          family,
          profileName: name,
          linkMatchingProfile: linkMatching,
        );
      }
    });
  }

  Future<void> _create(AppStore store) async {
    if (_busy || store.sync.familyCode != null) return;
    final name = _validatedName();
    if (name == null) return;
    store.saveThisPhoneProfile(name);
    await _run(() async {
      await store.createFamily();
    });
  }

  bool _confirmLeave = false;
  String? _error;

  /// "Who is using this phone": kept on this phone only, so each family member sees their own name.
  Widget _nameField(Palette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      UiText(
        'YOUR NAME ON THIS PHONE',
        style: mono(10, FontWeight.bold, p.secondary),
      ),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: p.field,
          borderRadius: BorderRadius.circular(12),
        ),
        child: TextField(
          key: const Key('family-your-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration.collapsed(
            hintText: uiCopy(context, 'e.g. Sarita'),
          ),
          style: TextStyle(fontSize: 16, color: p.text),
        ),
      ),
      const SizedBox(height: 14),
    ],
  );

  String get _nameSaved => context.read<AppStore>().userName;

  /// Saves the typed name as this phone's user (not shared); false when it is empty.
  String? _validatedName() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(
        () => _error = 'Enter your name so the family knows who you are.',
      );
      return null;
    }
    return name;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on SyncException catch (e) {
      _error = e.message;
    } on Object catch (e) {
      _error = 'Something went wrong: $e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _confirmLeave = false;
        _copied = false;
      });
    }
  }

  Widget _dietNote(Palette p) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: UiText(
      'Family diet plans are also shared.',
      style: TextStyle(fontSize: 13, color: p.secondary),
    ),
  );

  List<Widget> _originalCode(Palette p, String family) => [
    UiText('YOUR FAMILY CODE', style: mono(10, FontWeight.bold, p.secondary)),
    const SizedBox(height: 8),
    Row(
      children: [
        Expanded(
          child: UiText(
            formatFamilyCode(family),
            key: const Key('family-code'),
            style: mono(30, FontWeight.bold, p.text),
          ),
        ),
        PillButton(
          label: _copied ? 'Done' : 'Copy',
          icon: Icons.copy,
          foreground: AppColors.cyberCyan,
          background: AppColors.cyberCyan.withValues(alpha: .15),
          onTap: () async {
            await Clipboard.setData(
              ClipboardData(text: formatFamilyCode(family)),
            );
            if (mounted) setState(() => _copied = true);
          },
        ),
      ],
    ),
    const SizedBox(height: 10),
    UiText(
      'On the other phone: open Family, tap Family sync and enter this code. '
      'Its medicines, doses, family members and emergency contacts are then '
      'replaced by this family\'s, and both phones stay in step.',
      style: TextStyle(fontSize: 13, color: p.secondary),
    ),
  ];

  Widget _section(Palette p, {required List<Widget> children}) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(16),
    decoration: liquidGlassDecoration(dark: p.isDark, radius: 18, elevation: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final sync = store.sync;
    final inFamily = sync.familyCode != null;
    final error = _error ?? sync.lastError;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .9,
      child: IosSheetScaffold(
        title: 'Family Sync',
        titleIcon: const Icon(Icons.sync, color: AppColors.cyberCyan, size: 20),
        leading: SheetPillButton(
          label: 'Close',
          color: AppColors.cyberCyan,
          onTap: () {
            if (!_busy) Navigator.pop(context);
          },
        ),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          children: [
            if (inFamily) ...[
              if (AppConfig.backendNext)
                _section(
                  p,
                  children: [
                    PillButton(
                      key: const Key('create-short-family-invite'),
                      label: 'Get a 6-digit invite',
                      foreground: Colors.white,
                      background: AppColors.cyberCyan,
                      onTap: () =>
                          showFamilyInvite(context, family: sync.familyCode!),
                    ),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const UiText('Use original family code'),
                      children: _originalCode(p, sync.familyCode!),
                    ),
                  ],
                )
              else
                _section(p, children: _originalCode(p, sync.familyCode!)),
              _section(
                p,
                children: [
                  UiText(
                    switch (sync.state) {
                      SyncState.live => 'Family sync is on',
                      SyncState.connecting => 'Connecting...',
                      _ => 'Offline: your changes are kept and sent when you are back online.',
                    },
                    key: const Key('family-sync-status'),
                    style: TextStyle(fontSize: 13, color: p.text),
                  ),
                  const SizedBox(height: 6),
                  UiText(
                    sync.lastReceived == null
                        ? 'No change from another phone since the app opened.'
                        : 'Last change from another phone: ${TimeOfDay.fromDateTime(sync.lastReceived!).format(context)}',
                    key: const Key('family-last-received'),
                    style: TextStyle(fontSize: 12, color: p.secondary),
                  ),
                  const SizedBox(height: 8),
                  UiText(
                    'Shared: medicines, today\'s doses (taken or skipped), family members and '
                    'emergency contacts. Not shared yet: vitals, documents, insurance, chats.',
                    style: TextStyle(fontSize: 12, color: p.secondary),
                  ),
                  _dietNote(p),
                ],
              ),
              _section(
                p,
                children: [
                  _nameField(p),
                  PillButton(
                    key: const Key('family-save-name'),
                    label: store.thisPhoneProfile == null
                        ? 'Create my profile'
                        : 'Save my name',
                    foreground: AppColors.cyberCyan,
                    background: AppColors.cyberCyan.withValues(alpha: .15),
                    onTap: () {
                      final name = _validatedName();
                      if (name == null) return;
                      store.saveThisPhoneProfile(name);
                      setState(() => _error = null);
                    },
                  ),
                  if (!store.hasLinkedProfile &&
                      store.thisPhoneProfile != null) ...[
                    const SizedBox(height: 8),
                    PillButton(
                      key: const Key('family-create-own-profile'),
                      label: 'Create my profile',
                      foreground: AppColors.cyberCyan,
                      background: AppColors.cyberCyan.withValues(alpha: .15),
                      onTap: () {
                        final name = _validatedName();
                        if (name == null) return;
                        store.createThisPhoneProfile(name);
                        setState(() => _error = null);
                      },
                    ),
                  ],
                  const SizedBox(height: 8),
                  UiText(
                    'Each phone keeps its own name. The family sees "$_nameSaved took ..." '
                    'when you take a dose.',
                    style: TextStyle(fontSize: 12, color: p.secondary),
                  ),
                ],
              ),
              PillButton(
                key: const Key('family-leave'),
                label: _confirmLeave ? 'Tap again to leave' : 'Leave family',
                foreground: AppColors.primaryRed,
                background: AppColors.primaryRed.withValues(alpha: .12),
                padding: const EdgeInsets.symmetric(vertical: 16),
                onTap: () {
                  if (_busy) return;
                  if (!_confirmLeave) {
                    setState(() => _confirmLeave = true);
                    return;
                  }
                  _run(store.leaveFamily);
                },
              ),
            ] else ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final join in [false, true])
                    ChoiceChip(
                      key: Key(join ? 'choose-join' : 'choose-create'),
                      label: UiText(join ? 'Join a family' : 'Start a family'),
                      selected: _joining == join,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() {
                              _joining = join;
                              _error = null;
                            }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _section(p, children: [_nameField(p)]),
              if (!_joining)
                _section(
                  p,
                  children: [
                    UiText(
                      'Start a family',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    UiText(
                      'Uploads this phone\'s medicines, doses, family members and emergency '
                      'contacts to your private family space and gives you a code to share. '
                      'Only phones that enter the code can see them.',
                      style: TextStyle(fontSize: 13, color: p.secondary),
                    ),
                    _dietNote(p),
                    const SizedBox(height: 14),
                    PillButton(
                      key: const Key('family-create'),
                      label: _busy ? 'Please wait...' : 'Create family',
                      foreground: Colors.white,
                      gradient: AppColors.heroRedGradient,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      onTap: () => _create(store),
                    ),
                  ],
                ),
              if (_joining)
                _section(
                  p,
                  children: [
                    UiText(
                      'Join a family',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    UiText(
                      _legacyCode ? _joinNotice : _shortJoinNotice,
                      style: TextStyle(fontSize: 13, color: p.secondary),
                    ),
                    _dietNote(p),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.field,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: TextField(
                        key: const Key('family-code-input'),
                        controller: _code,
                        keyboardType: _legacyCode
                            ? TextInputType.text
                            : TextInputType.number,
                        inputFormatters: _legacyCode
                            ? null
                            : [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(6),
                              ],
                        textCapitalization: TextCapitalization.characters,
                        autocorrect: false,
                        decoration: InputDecoration.collapsed(
                          hintText: _legacyCode ? 'ABCD-EFGH' : '123456',
                        ),
                        style: mono(22, FontWeight.bold, p.text),
                      ),
                    ),
                    const SizedBox(height: 14),
                    PillButton(
                      key: const Key('family-join'),
                      label: _busy ? 'Please wait...' : 'Join family',
                      foreground: Colors.white,
                      background: AppColors.cyberCyan,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      onTap: () => _join(store),
                    ),
                    if (AppConfig.backendNext)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                FocusScope.of(context).unfocus();
                                setState(() {
                                  _legacyCode = !_legacyCode;
                                  _code.clear();
                                  _error = null;
                                });
                              },
                        child: UiText(
                          _legacyCode
                              ? 'Use a 6-digit invite'
                              : 'Use original family code',
                        ),
                      ),
                  ],
                ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: UiText(
                  error,
                  key: const Key('family-sync-error'),
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.primaryRed,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
