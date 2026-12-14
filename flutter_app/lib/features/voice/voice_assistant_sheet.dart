import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/ai_api.dart';
import '../../core/api/api_client.dart';
import '../../core/config/app_config.dart';
import '../../core/platform/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/motion.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/voice_interaction.dart';
import '../../store/app_store.dart';
import '../diet/diet_sheet.dart';
import '../doctors/clinic_booking_sheet.dart';
import '../doctors/clinic_bookings.dart';
import '../doctors/doctor_directory_api.dart';
import '../doctors/doctor_profile_sheet.dart';
import '../doctors/nearby_doctors.dart';
import '../emergency/emergency_sheet.dart';
import '../family/family_photo.dart';
import '../family/family_screen.dart';
import '../family/family_sync_sheet.dart';
import '../insurance/insurance_comparison_sheet.dart';
import '../insurance/insurance_sheet.dart';
import '../language/language_sheet.dart';
import '../notifications/notification_center_sheet.dart';
import '../notifications/refill_inventory_sheet.dart';
import '../profile/add_vital_sheet.dart';
import '../profile/profile_screen.dart';
import '../savings/savings_sheet.dart';
import '../scanner/scanner_sheet.dart';
import '../schemes/schemes_sheet.dart';
import '../vault/vault_beam_sheet.dart';
import '../vault/vault_api.dart';
import '../vault/vault_screen.dart';
import 'agent/agent_tools.dart';
import 'agent/voice_agent.dart';
import 'voice_assistant_controller.dart';
import 'voice_platform.dart';

Future<void> showVoiceAssistant(
  BuildContext context, {
  VoiceAssistantController? controller,
}) => showIosSheet<void>(
  context,
  (sheetContext) => Padding(
    padding: EdgeInsets.only(
      bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
    ),
    child: SafeArea(
      top: false,
      child: VoiceAssistantSheet(controller: controller),
    ),
  ),
);

const _suggested = [
  'Can I take Paracetamol with Metformin?',
  'Are Jan Aushadhi generic medicines safe?',
  'What should I do if I missed my morning BP dose?',
  'How do I file a cashless insurance claim?',
  'What should I eat to avoid acid reflux with my pills?',
];

/// `VoiceHealthAssistantView` (Views/VoiceHealthAssistantView.swift): chat history, suggested
/// questions, a typed fallback and the mic button. The answers come from the backend proxy.
///
/// ⚕️ (medical review) The model gives general information only (its prompt forbids diagnosis and
/// doses) but its answers are not clinically reviewed. The sheet says so under the welcome text.
class VoiceAssistantSheet extends StatefulWidget {
  const VoiceAssistantSheet({super.key, this.controller});

  /// Tests inject a controller with fake microphone, speaker and API.
  final VoiceAssistantController? controller;

  @override
  State<VoiceAssistantSheet> createState() => _VoiceAssistantSheetState();
}

class _VoiceAssistantSheetState extends State<VoiceAssistantSheet> {
  late final VoiceAssistantController _c;
  late final bool _ownsController;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _shownCount = -1;

  @override
  void initState() {
    super.initState();
    final store = context.read<AppStore>();
    _ownsController = widget.controller == null;
    final client = context.read<ApiClient>();
    final api = AiApi(client);
    final speaker = _ownsController ? FlutterTtsSpeaker() : null;
    if (speaker != null) unawaited(speaker.prepare(store.currentLanguage.code));
    final tools = AgentTools(
      store,
      directory: DoctorDirectoryApi(client),
      vault: VaultApi(client),
    );
    _c =
        widget.controller ??
        VoiceAssistantController(
          api: api,
          recorder: RecordPackageRecorder(),
          speaker: speaker!,
          language: store.currentLanguage,
          onInteraction: store.addVoiceInteraction,
          // The assistant can look up and change the app's data (changes are confirmed first).
          agent: VoiceAgent(api: api, tools: tools, confirm: _confirm),
          userName: () => store.userName,
          onFinished: () => _finishAction(tools),
          startLiveTranscription: client.startLiveTranscription,
        );
    _c.addListener(_onChange);
  }

  Future<void> _finishAction(AgentTools tools) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final panel = tools.openSheet;
    if (panel == null && !tools.openedScreen) return;
    final search = tools.doctorSearch;
    final profile = tools.doctorProfile;
    final registration = tools.registration;
    final dial = tools.clinicDial;
    final patient = tools.bookingPatientFilter;
    final beam = tools.vaultQr;
    final vaultRequest = tools.vaultRequest;
    final scanner = tools.scannerRequest;
    final family = tools.familyRequest;
    final health = tools.healthRequest;
    final benefit = tools.benefitRequest;
    tools.clearPresentation();
    final navigator = Navigator.of(context);
    final host = navigator.context;
    if (!await navigator.maybePop() || !host.mounted) return;
    switch (panel) {
      case 'benefit_action' when benefit != null:
        if (benefit.family != tools.store.sync.familyCode ||
            benefit.owner != tools.store.thisPhoneProfile?.id) {
          return;
        }
        switch (benefit.panel) {
          case BenefitVoicePanel.policy:
            await showInsuranceVault(host, policyId: benefit.id);
          case BenefitVoicePanel.addPolicy:
            await showIosSheet(
              host,
              (_) => AddPolicySheet(prefill: benefit.policy),
            );
          case BenefitVoicePanel.comparison:
            await showIosSheet(
              host,
              (_) => InsuranceComparisonSheet(initial: benefit.comparison),
            );
          case BenefitVoicePanel.scheme:
            final scheme = tools.store.govtSchemes
                .where((s) => s.acronym == benefit.id)
                .firstOrNull;
            if (scheme == null) {
              await showGovtSchemes(host);
            } else {
              await showIosSheet(
                host,
                (_) => SchemeDetailSheet(scheme: scheme),
              );
            }
          case BenefitVoicePanel.savings:
            await showMedicineSavings(
              host,
              query: benefit.id ?? '',
              memberId: benefit.memberId,
            );
          case BenefitVoicePanel.diet:
            final planId = benefit.id;
            if (planId == null || tools.store.dietPlanById(planId) != null) {
              await showDietPlan(host, planId: planId);
            }
        }
      case 'health_action' when health != null:
        if (health.family != tools.store.sync.familyCode ||
            health.owner != tools.store.thisPhoneProfile?.id) {
          return;
        }
        final contact = tools.store.emergencyContacts
            .where((contact) => contact.id == health.contactId)
            .firstOrNull;
        switch (health.panel) {
          case HealthVoicePanel.history:
            await showLoggedVitals(host, health.vital);
          case HealthVoicePanel.log:
            await showAddVitalSheet(
              host,
              initialType: health.vital,
              empty: true,
            );
          case HealthVoicePanel.sos:
            await showEmergencyHelp(host);
          case HealthVoicePanel.contacts:
            await showEmergencyHelp(host, contactsOnly: true);
          case HealthVoicePanel.contactEditor
              when health.contactId == null || contact != null:
            await showEmergencyContactEditor(host, contact: contact);
          case HealthVoicePanel.dial when contact != null:
            await showEmergencyHelp(
              host,
              contactsOnly: true,
              dialContactId: contact.id,
            );
          default:
            break;
        }
      case 'family_action' when family != null:
        if (family.family != tools.store.sync.familyCode) return;
        final member = tools.store.familyMembers
            .where((member) => member.id == family.memberId)
            .firstOrNull;
        switch (family.panel) {
          case FamilyVoicePanel.sync:
            await showIosSheet(
              host,
              (_) => FamilySyncSheet(
                entry: family.syncEntry,
                inviteCode: family.inviteCode,
              ),
            );
          case FamilyVoicePanel.profile when member != null:
            await showFamilyMemberProfile(host, member.id);
          case FamilyVoicePanel.edit when member != null:
            await showFamilyMemberEditor(host, member: member);
          case FamilyVoicePanel.add:
            await showFamilyMemberEditor(host);
          case FamilyVoicePanel.photo when member != null:
            await showFamilyPhoto(host, member);
          case FamilyVoicePanel.pickPhoto when member != null:
            await showFamilyMemberProfile(
              host,
              member.id,
              pickPhotoOnOpen: true,
            );
          default:
            break;
        }
      case 'diet':
        await showDietPlan(host);
      case 'govt_schemes':
        await showGovtSchemes(host);
      case 'insurance':
        await showInsuranceVault(host);
      case 'insurance_comparison':
        await showIosSheet(host, (_) => const InsuranceComparisonSheet());
      case 'medicine_savings':
        await showMedicineSavings(host);
      case 'notifications' || 'reminder_settings':
        await showNotificationCenter(host);
      case 'medicine_stock':
        await showIosSheet(host, (_) => const RefillInventorySheet());
      case 'prescription_scan':
        if (scanner != null &&
            (scanner.family != tools.store.sync.familyCode ||
                !tools.store.isVaultPatientAvailable(scanner.patient))) {
          return;
        }
        await showPrescriptionScanner(
          host,
          medicineBox: scanner?.medicineBox ?? false,
          openCamera: scanner?.camera,
          patient: scanner?.patient,
        );
      case 'vault_records' when vaultRequest != null:
        if (vaultRequest.family != tools.store.sync.familyCode ||
            !tools.store.isVaultPatientAvailable(vaultRequest.patient)) {
          return;
        }
        await showIosSheet(
          host,
          (sheet) => SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .94,
            child: IosSheetScaffold(
              title: 'Medical Vault',
              leading: SheetPillButton(
                label: 'Close',
                onTap: () => Navigator.of(sheet).pop(),
              ),
              child: VaultScreen(
                initialPatient: vaultRequest.patient,
                initialCategory: vaultRequest.category,
                initialQuery: vaultRequest.query,
                openMatch: vaultRequest.openMatch,
                importOnOpen: vaultRequest.importing,
              ),
            ),
          ),
        );
      case 'language':
        await showLanguageSheet(host);
      case 'bookings':
        await showIosSheet(
          host,
          (_) => ReferenceSheet(
            title: 'Bookings',
            child: ClinicBookings(initialPatient: patient),
          ),
        );
      case 'doctor_profile' when profile != null:
        await showIosSheet(
          host,
          (_) => DoctorProfileSheet(
            listing: profile.listing,
            initialProfile: profile,
          ),
        );
      case 'clinic_dial' when profile != null && dial != null:
        if (!await openClinicDialer(dial) && host.mounted) {
          await showIosSheet(host, (_) => ClinicBookingSheet(profile: profile));
        }
      case 'clinic_contact' when profile != null:
        await showIosSheet(host, (_) => ClinicBookingSheet(profile: profile));
      case 'doctor_registration' when registration != null:
        await showDialog<void>(
          context: host,
          builder: (dialog) => AlertDialog(
            title: const UiText('Check a doctor’s registration'),
            content: DoctorRegistrationResult(result: registration),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const UiText('Done'),
              ),
            ],
          ),
        );
      case 'doctor_search' when search != null:
        await showIosSheet(
          host,
          (_) => ReferenceSheet(
            title: 'Find Doctors',
            child: NearbyDoctors(initialSearch: search),
          ),
        );
      case 'vault_qr'
          when beam != null &&
              beam.family == tools.store.sync.familyCode &&
              tools.store.isVaultPatientAvailable(beam.patient):
        await showIosSheet(
          host,
          (sheet) => SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .94,
            child: VaultBeamSheet(
              patient: beam.patient,
              familyRecords: const [],
              generateOnOpen: true,
            ),
          ),
        );
    }
  }

  /// "Mark Paracetamol (08:00 AM) as taken?" with Yes / No; dismissing counts as No.
  Future<bool> _confirm(String question) async {
    if (!mounted) return false;
    final p = Palette.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const UiText('Confirm'),
        content: UiText(question, key: const Key('agent-confirm-text')),
        actions: [
          PillButton(
            key: const Key('agent-confirm-no'),
            label: 'No',
            foreground: p.text,
            background: p.card,
            onTap: () => Navigator.pop(ctx, false),
          ),
          PillButton(
            key: const Key('agent-confirm-yes'),
            label: 'Yes',
            foreground: Colors.white,
            background: AppColors.cyberCyan,
            onTap: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c.removeListener(_onChange);
    _c.cancel();
    if (_ownsController) _c.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String? get _status {
    switch (_c.state) {
      case VoiceState.idle:
        return _c.notice;
      case VoiceState.listening:
        return _c.transcript.isEmpty
            ? 'Listening to your voice... Speak clearly'
            : _c.transcript;
      case VoiceState.transcribing:
        return 'Understanding your question...';
      case VoiceState.thinking:
        return 'Thinking...';
      case VoiceState.speaking:
        return 'Speaking...';
      case VoiceState.failed:
        return _c.errorMessage;
    }
  }

  void _submitTyped() {
    final text = _input.text.trim();
    if (text.isEmpty || _c.isBusy || _c.isListening) return;
    _c.ask(text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    _c.language = store.currentLanguage;
    final p = Palette.of(context);
    final items = [...store.voiceInteractions]
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (items.length != _shownCount) {
      _shownCount = items.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    }

    return Column(
      children: [
        _header(p),
        Expanded(
          child: ListView.builder(
            key: const Key('voice-thread'),
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
            itemCount: items.length + 1,
            itemBuilder: (_, index) {
              if (index == 0) return _intro(p);
              final item = items[items.length - index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _Bubble(
                  key: Key('voice-bubble-${item.id}'),
                  interaction: item,
                ),
              );
            },
          ),
        ),
        _composer(p),
      ],
    );
  }

  Widget _header(Palette p) => DecoratedBox(
    decoration: BoxDecoration(
      color: p.card,
      border: Border(bottom: BorderSide(color: p.line)),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 14, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('voice-close'),
            tooltip: uiCopy(context, 'Close'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const BackButtonIcon(),
            color: p.text,
          ),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.quantumPurple.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.graphic_eq_rounded,
              size: 20,
              color: p.isDark ? p.text : AppColors.quantumPurple,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: UiText(
              'Ask by Voice',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: p.text,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _intro(Palette p) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: p.card,
          border: Border.all(color: p.line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiText(
                'Ask any question about your medicines, diet or insurance. Answers are general information only, not medical advice. Ask your doctor or pharmacist before changing any medicine.',
                key: const Key('voice-welcome'),
                style: TextStyle(fontSize: 12, height: 1.4, color: p.secondary),
              ),
              if (AppConfig.backendNext) ...[
                const SizedBox(height: 8),
                UiText(
                  'Google Gemini processes audio, questions and relevant saved details. Use fictional data during beta testing.',
                  key: const Key('voice-privacy'),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: p.secondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (index, question) in _suggested.indexed)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ActionChip(
                  key: Key('voice-chip-$index'),
                  label: UiText(
                    question,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                  backgroundColor: p.card,
                  side: BorderSide(color: p.line),
                  shape: const StadiumBorder(),
                  onPressed: _c.isBusy || _c.isListening
                      ? null
                      : () => _c.ask(uiCopy(context, question)),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
    ],
  );

  Widget _composer(Palette p) {
    final status = _status;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          children: [
            if (status != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                child: Row(
                  children: [
                    if (_c.isListening) ...[
                      _Waveform(active: Motion.of(context)),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Semantics(
                        liveRegion: !_c.isListening || _c.transcript.isEmpty,
                        child: Text(
                          _c.isListening && _c.transcript.isNotEmpty
                              ? status
                              : uiCopy(context, status),
                          key: const Key('voice-status'),
                          maxLines: _c.isListening ? 2 : null,
                          overflow: _c.isListening
                              ? TextOverflow.ellipsis
                              : null,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _c.state == VoiceState.failed
                                ? p.accent
                                : p.secondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('voice-input'),
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submitTyped(),
                    style: TextStyle(fontSize: 15, color: p.text),
                    decoration: InputDecoration(
                      hintText: uiCopy(context, 'Message'),
                      hintStyle: TextStyle(color: p.secondary),
                      filled: true,
                      fillColor: p.screen,
                      isDense: true,
                      constraints: const BoxConstraints(minHeight: 48),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: p.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: p.accent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (context, draft, _) {
                    final stop =
                        _c.isListening || _c.state == VoiceState.speaking;
                    final send = !stop && draft.text.trim().isNotEmpty;
                    return SizedBox.square(
                      dimension: 48,
                      child: IconButton(
                        key: Key(send ? 'voice-send' : 'voice-mic'),
                        tooltip: uiCopy(
                          context,
                          stop ? 'Stop' : (send ? 'Send' : 'Ask by Voice'),
                        ),
                        onPressed: _c.isBusy
                            ? null
                            : send
                            ? _submitTyped
                            : () {
                                if (!stop) FocusScope.of(context).unfocus();
                                Haptics.medium();
                                _c.toggleListening();
                              },
                        style: IconButton.styleFrom(
                          backgroundColor: _c.isListening
                              ? AppColors.primaryRed
                              : AppColors.quantumPurple,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: p.line,
                          disabledForegroundColor: p.secondary,
                        ),
                        icon: Icon(
                          stop
                              ? Icons.stop_rounded
                              : (send
                                    ? Icons.send_rounded
                                    : Icons.mic_none_rounded),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact live recording indicator beside the transcript.
class _Waveform extends StatefulWidget {
  const _Waveform({required this.active});

  final bool active;

  @override
  State<_Waveform> createState() => _WaveformState();
}

class _WaveformState extends State<_Waveform>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _anim.repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const Key('voice-waveform'),
    height: 18,
    child: AnimatedBuilder(
      animation: _anim,
      builder: (_, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < 7; i++)
            Container(
              width: 2,
              height:
                  4 +
                  12 *
                      (0.5 +
                          0.5 * math.sin(_anim.value * 2 * math.pi + i * 0.7)),
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: AppColors.primaryRed,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Keep the question and its answer in the same history entry.
class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.interaction});

  final VoiceHealthInteraction interaction;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final i = interaction;
    final action = i.actionSuggestion;
    final accent = i.isEmergencyWarning
        ? p.accent
        : (p.isDark ? p.secondary : AppColors.cyberCyan);
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * 0.82,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: AppColors.quantumPurple,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(18),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(18),
                  bottomEnd: Radius.circular(5),
                ),
              ),
              child: SelectionArea(
                child: Text(
                  i.isSample ? uiCopy(context, i.userQuestion) : i.userQuestion,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.9),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.card,
                border: Border.all(
                  color: i.isEmergencyWarning ? accent : p.line,
                ),
                borderRadius: const BorderRadiusDirectional.only(
                  topStart: Radius.circular(18),
                  topEnd: Radius.circular(18),
                  bottomStart: Radius.circular(5),
                  bottomEnd: Radius.circular(18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 7,
                    children: [
                      if (i.isSample)
                        UiText(
                          'SAMPLE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: p.secondary,
                          ),
                        ),
                      UiText(
                        i.category,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SelectionArea(
                    child: Text(
                      i.isSample
                          ? uiCopy(context, i.spokenAnswer)
                          : i.spokenAnswer,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: p.text,
                      ),
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      uiCopy(context, 'Action: {0}').replaceFirst(
                        '{0}',
                        i.isSample ? uiCopy(context, action) : action,
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
