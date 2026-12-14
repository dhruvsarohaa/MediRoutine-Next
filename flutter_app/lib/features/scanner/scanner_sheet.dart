import 'package:mediroutine/core/i18n/ui_text.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/ai_api.dart';
import '../../core/api/api_client.dart';
import '../../core/config/app_config.dart';
import '../../core/platform/haptics.dart';
import '../../core/platform/vault_files.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/medicine_form_icon.dart';
import '../../core/theme/motion.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/medicine.dart' show newId;
import '../../store/app_store.dart';
import 'scanner_logic.dart';
import 'scanner_models.dart';

/// Picks a picture from the camera or the gallery; null when cancelled.
typedef PickScannerImage = Future<Uint8List?> Function({required bool camera});

/// Sends a picture to the reader. [mode] is `prescription` or `medicine_box`.
typedef ReadScannerImage = Future<PrescriptionScan> Function(
  Uint8List image,
  String mimeType,
  String mode,
);

/// Large pictures are scaled down by the picker. 1600 px: Gemini reads a 2400 px and a 1600 px photo
/// with the same number of image tokens (measured 2026-11-03), while the smaller file uploads faster
/// over mobile data and uses fewer of Groq's per-minute tokens.
Future<Uint8List?> pickWithImagePicker({required bool camera}) async {
  final file = await ImagePicker().pickImage(
    source: camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 85,
  );
  return file?.readAsBytes();
}

Future<void> showPrescriptionScanner(
  BuildContext context, {
  PickScannerImage? pickImage,
  ReadScannerImage? readImage,
  Future<void> Function(String, Uint8List) saveOriginal = saveVaultFile,
  bool medicineBox = false,
  bool? openCamera,
  String? patient,
}) => showIosSheet<void>(
  context,
  (_) => PrescriptionScannerSheet(
    pickImage: pickImage,
    readImage: readImage,
    saveOriginal: saveOriginal,
    medicineBox: medicineBox,
    openCamera: openCamera,
    patient: patient,
  ),
);

enum _Phase { idle, reading, result, error }

/// `AIPrescriptionScannerView` (Views/AIPrescriptionScannerView.swift), now reading real pictures.
///
/// The Swift screen ignored the picture and showed stored samples; those samples are gone. A photo
/// is read by the backend (`POST /ai/prescription`: Gemini and Groq read it independently and
/// Gemini reconciles them). ⚕️ (medical review) AI can misread handwriting, so: the screen says so,
/// every reading shows its confidence, medicines the readers were unsure about or disagreed on start
/// **unticked** and must be ticked (or edited) by the user, nothing is imported without a
/// confirmation, and no interaction or dose check is made.
class PrescriptionScannerSheet extends StatefulWidget {
  const PrescriptionScannerSheet({
    super.key,
    this.pickImage,
    this.readImage,
    this.saveOriginal = saveVaultFile,
    this.medicineBox = false,
    this.openCamera,
    this.patient,
  });

  final PickScannerImage? pickImage;
  final ReadScannerImage? readImage;
  final Future<void> Function(String id, Uint8List image) saveOriginal;
  final bool medicineBox;
  final bool? openCamera;
  final String? patient;

  @override
  State<PrescriptionScannerSheet> createState() =>
      _PrescriptionScannerSheetState();
}

class _PrescriptionScannerSheetState extends State<PrescriptionScannerSheet>
    with SingleTickerProviderStateMixin {
  late final _laser = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late int _mode = widget.medicineBox ? 1 : 0;
  _Phase _phase = _Phase.idle;
  Uint8List? _picture;
  PrescriptionScan? _scan;
  String? _error;
  bool _showTranscript = false;
  bool _importing = false;
  bool _picking = false;
  int _run = 0; // ignores answers of an abandoned read
  String? _openedFamily;

  String get _modeName => _mode == 0 ? 'prescription' : 'medicine_box';

  @override
  void initState() {
    super.initState();
    _openedFamily = context.read<AppStore>().sync.familyCode;
    final camera = widget.openCamera;
    if (camera != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_pick(camera: camera));
        }
      });
    }
  }

  @override
  void dispose() {
    _run++;
    _laser.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool camera}) async {
    if (_picking) return;
    _picking = true;
    Haptics.medium();
    Uint8List? bytes;
    try {
      bytes = await (widget.pickImage ?? pickWithImagePicker)(camera: camera);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _error = 'Could not open the ${camera ? 'camera' : 'photos'}: $e';
      });
      return;
    } finally {
      _picking = false;
    }
    if (bytes == null || !mounted) return;
    _picture = bytes;
    await _read();
  }

  Future<void> _read() async {
    final image = _picture;
    if (image == null) return;
    final run = ++_run;
    setState(() {
      _phase = _Phase.reading;
      _error = null;
      _scan = null;
    });
    if (Motion.of(context)) _laser.repeat(reverse: true);
    try {
      final mime = sniffImageMime(image);
      final reader =
          widget.readImage ??
          (img, m, mode) =>
              AiApi(context.read<ApiClient>())
                  .readPrescription(img, mimeType: m, mode: mode);
      final scan = await reader(image, mime, _modeName);
      if (!mounted || run != _run) return;
      _laser.stop();
      if (!scan.isPrescription || scan.medicines.isEmpty) {
        setState(() {
          _phase = _Phase.error;
          _error = _mode == 0
              ? 'No medicines could be found in this picture. Make sure the whole prescription is in the photo, in good light, and try again.'
              : 'No medicine could be found in this picture. Show the name on the box or strip clearly and try again.';
        });
        return;
      }
      Haptics.success();
      setState(() {
        _scan = scan;
        _phase = _Phase.result;
      });
    } on ApiException catch (e) {
      if (!mounted || run != _run) return;
      _laser.stop();
      setState(() {
        _phase = _Phase.error;
        _error = e.message;
      });
    }
  }

  void _reset() {
    _run++;
    _laser.stop();
    setState(() {
      _phase = _Phase.idle;
      _picture = null;
      _scan = null;
      _error = null;
      _showTranscript = false;
    });
  }

  List<ScannedMedicine> get _selected => [
    for (final m in _scan?.medicines ?? const <ScannedMedicine>[])
      if (m.selected) m,
  ];

  Future<void> _edit(ScannedMedicine m) async {
    final r = await showDialog<_Edit>(
      context: context,
      builder: (_) => _EditDialog(m, canSchedule: _mode == 0),
    );
    if (r == null || r.name.isEmpty) return;
    setState(() {
      m.name = r.name;
      m.dosage = r.dosage;
      final frequencyChanged = m.frequencyText != r.frequency;
      m.frequencyText = r.frequency;
      m.duration = r.duration;
      final parsed = slotsFromFrequency(m.frequencyText);
      if (r.slots != null) {
        m.slots = r.slots!;
        m.asNeeded = m.slots.isEmpty && (parsed?.asNeeded ?? m.asNeeded);
      } else if (parsed != null) {
        m.slots = parsed.slots;
        m.asNeeded = parsed.asNeeded;
      } else if (frequencyChanged || m.frequencyText.isEmpty) {
        m.slots = [];
        m.asNeeded = false;
      }
      m.needsCheck = false; // the user has looked at it and corrected it
      m.checkReason = '';
      m.selected = true;
    });
  }

  Future<void> _import(AppStore store) async {
    if (_importing) return;
    final patient = widget.patient;
    bool sameScope() =>
        patient == null ||
        (store.sync.familyCode == _openedFamily &&
            store.isVaultPatientAvailable(patient));
    if (!sameScope()) {
      _profileChanged();
      return;
    }
    final person = store.familyMembers
        .where((person) => person.id == patient)
        .firstOrNull;
    final name = person?.name ?? store.userName;
    final profileLabel = person == null
        ? name
        : store.memberPickerLabel(person);
    final scan = _scan!;
    final items = _selected;
    if (items.isEmpty) return;
    final stockOnly = items.where((item) => item.doseHours.isEmpty).length;
    final other =
        scan.patientName.isNotEmpty &&
        !scan.patientName.toLowerCase().contains(name.toLowerCase());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: UiText(
          'Import ${items.length} medicine${items.length == 1 ? '' : 's'}?',
        ),
        content: UiText(
          'Please check each name and strength against your prescription first. AI can misread handwriting.\n\n'
          '${other ? 'This prescription names "${scan.patientName}", but the medicines will be added for $profileLabel.\n\n' : ''}'
          '${patient != null && !other ? 'Patient: $profileLabel.\n\n' : ''}'
          '${stockOnly > 0 ? '$stockOnly selected medicine(s) have no reminder times and will be added to stock only. You can set times in the medicine editor.\n\n' : ''}'
          'Selected medicines are added to stock and recorded in the Medical Vault. Entries with reminder times also appear in Schedule. '
          'Scheduled doses need Android notification permission. If it is off, request it from the Reminder Status card in Notification Center.',
          key: const Key('scanner-confirm-text'),
        ),
        actions: [
          TextButton(
            key: const Key('scanner-import-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: const UiText('Cancel'),
          ),
          TextButton(
            key: const Key('scanner-import-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const UiText(
              'Import',
              style: TextStyle(color: AppColors.primaryRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!sameScope()) {
      _profileChanged();
      return;
    }
    setState(() => _importing = true);
    final image = _picture;
    final id = _mode == 0 && !kIsWeb && image != null ? newId() : null;
    String? fileName;
    if (id != null && image != null) {
      try {
        await widget.saveOriginal(id, image);
        fileName = 'Prescription.${sniffImageMime(image).split('/').last}';
      } on Object {
        if (mounted) {
          setState(() => _importing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: UiText(
                'Could not save the prescription image. Try importing again.',
              ),
            ),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    if (!sameScope()) {
      setState(() => _importing = false);
      _profileChanged();
      return;
    }
    final count = store.importScannedPrescription(
      scan,
      items,
      documentId: id,
      fileName: fileName,
      fileSize: fileName == null ? '' : '${(image!.length / 1000).ceil()} KB',
      patient: patient,
    );
    if (!mounted) return;
    final hasScheduledDoses = stockOnly < items.length;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const UiText('Medicines Imported'),
        content: UiText(
          patient == null
              ? 'Added $count medicine${count == 1 ? '' : 's'} to stock. ${items.length - stockOnly} scheduled.'
              : 'Added $count medicine${count == 1 ? '' : 's'} for $profileLabel. ${items.length - stockOnly} scheduled.',
          key: const Key('scanner-imported-text'),
        ),
        actions: [
          TextButton(
            key: const Key('scanner-imported-ok'),
            onPressed: () => Navigator.of(c).pop(),
            child: UiText(hasScheduledDoses ? 'View Schedule' : 'Done'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (hasScheduledDoses) {
      store.openSchedule(memberId: person?.id);
    }
    Navigator.of(context).pop();
  }

  void _profileChanged() => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: UiText('The patient profile changed. Open the scanner again.'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    return IosSheetScaffold(
      title: 'Prescription Scanner',
      trailing: SheetPillButton(
        key: const Key('scanner-done'),
        label: 'Done',
        bold: true,
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          _modePicker(p),
          const SizedBox(height: 16),
          _viewfinder(p),
          const SizedBox(height: 16),
          _pickButtons(p),
          const SizedBox(height: 16),
          ..._body(store, p),
        ],
      ),
    );
  }

  List<Widget> _body(AppStore store, Palette p) {
    switch (_phase) {
      case _Phase.idle:
        return [_info(p)];
      case _Phase.reading:
        return [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              key: const Key('scanner-reading'),
              children: [
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(height: 12),
                UiText(
                  _mode == 0
                      ? 'Reading your prescription...'
                      : 'Reading the medicine pack...',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 4),
                UiText(
                  AppConfig.backendNext
                      ? 'Claude is reading the image. This can take up to a minute. Review the results before importing.'
                      : 'Two AI readers look at every part of the picture and compare. This can take up to a minute.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: p.secondary),
                ),
              ],
            ),
          ),
        ];
      case _Phase.error:
        return [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                Container(
                  key: const Key('scanner-error'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.primaryRed.withValues(alpha: 0.3),
                    ),
                  ),
                  child: UiText(
                    _error ?? 'Something went wrong.',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryRed,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_picture != null)
                  PillButton(
                    key: const Key('scanner-retry'),
                    label: 'Try Reading Again',
                    icon: Icons.refresh,
                    foreground: Colors.white,
                    gradient: AppColors.heroRedGradient,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    onTap: _read,
                  ),
              ],
            ),
          ),
        ];
      case _Phase.result:
        return _result(store, p);
    }
  }

  Widget _info(Palette p) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Container(
      key: const Key('scanner-info'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cyberCyan.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cyberCyan.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UiText(
            _mode == 0
                ? 'Take a photo of your prescription'
                : 'Take a photo of the medicine box or strip',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 6),
          UiText(
            'Put the whole page in the picture, in good light, without shadows. You will check every medicine before anything is added.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: p.secondary),
          ),
          const SizedBox(height: 8),
          UiText(
            AppConfig.backendNext
                ? 'Your photo is sent through your MediRoutine server to Anthropic Claude to be read. When you confirm a prescription import on Android, the photo is saved to your Vault.'
                : 'Your photo is sent through your MediRoutine server to Google Gemini and Groq to be read. When you confirm a prescription import on Android, the photo is saved to your Vault.',
            key: const Key('scanner-privacy'),
            style: TextStyle(fontSize: 11.5, height: 1.4, color: p.secondary),
          ),
          if (AppConfig.backendNext) ...[
            const SizedBox(height: 4),
            UiText(
              'Use fictional data during beta testing.',
              style: TextStyle(fontSize: 11.5, height: 1.4, color: p.secondary),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _modePicker(Palette p) => Container(
    margin: const EdgeInsets.fromLTRB(20, 4, 20, 0),
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: p.secondary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        for (final (i, label) in [
          "Doctor's Prescription",
          'Medicine Box / Strip',
        ].indexed)
          Expanded(
            child: GestureDetector(
              key: Key('scanner-mode-$i'),
              onTap: _phase == _Phase.reading
                  ? null
                  : () => setState(() => _mode = i),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: _mode == i ? p.accentSurface : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: UiText(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.text,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _viewfinder(Palette p) => Container(
    height: _picture == null ? 220 : 380,
    margin: const EdgeInsets.symmetric(horizontal: 20),
    child: Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: _picture == null
                ? Container(
                    key: const Key('scanner-placeholder'),
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: p.line),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.document_scanner_outlined,
                            size: 36,
                            color: p.accent,
                          ),
                          const SizedBox(height: 10),
                          UiText(
                            'Your picture appears here',
                            style: TextStyle(color: p.secondary),
                          ),
                        ],
                      ),
                    ),
                  )
                : Image.memory(
                    _picture!,
                    key: const Key('scanner-picture'),
                    fit: BoxFit.contain,
                    width: double.infinity,
                  ),
          ),
        ),
        for (final (align, rot) in [
          (Alignment.topLeft, 0),
          (Alignment.topRight, 1),
          (Alignment.bottomLeft, 3),
          (Alignment.bottomRight, 2),
        ])
          // IgnorePointer: the corners overlap the clear button and must not take its taps.
          IgnorePointer(
            child: Align(
              alignment: align,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: RotatedBox(
                  quarterTurns: rot,
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CustomPaint(painter: _CornerPainter()),
                  ),
                ),
              ),
            ),
          ),
        if (_phase == _Phase.reading)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _laser,
              builder: (_, _) => Align(
                alignment: Alignment(0, -0.9 + 1.8 * _laser.value),
                child: Container(
                  height: 3.5,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        AppColors.cyberCyan,
                        AppColors.cyberCyan,
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_picture != null && _phase != _Phase.reading)
          Positioned(
            top: 14,
            right: 14,
            child: GestureDetector(
              key: const Key('scanner-new'),
              onTap: _reset,
              child: const Icon(
                Icons.cancel,
                size: 28,
                color: Colors.white,
                shadows: [Shadow(blurRadius: 6)],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _pickButtons(Palette p) {
    final busy = _phase == _Phase.reading;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Opacity(
        opacity: busy ? 0.5 : 1,
        child: IgnorePointer(
          ignoring: busy,
          child: Row(
            children: [
              Expanded(
                child: PillButton(
                  key: const Key('scanner-camera'),
                  label: 'Scan via Camera',
                  icon: Icons.document_scanner_outlined,
                  foreground: Colors.white,
                  gradient: AppColors.heroRedGradient,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  onTap: () => _pick(camera: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PillButton(
                  key: const Key('scanner-photos'),
                  label: 'From Photos',
                  icon: Icons.photo_library_outlined,
                  foreground: p.text,
                  background: p.secondary.withValues(alpha: 0.12),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  onTap: () => _pick(camera: false),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _box(
    Palette p,
    Widget child, {
    Color? fill,
    Color? border,
    double radius = 16,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: fill ?? p.card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border ?? p.line),
    ),
    child: child,
  );

  List<Widget> _result(AppStore store, Palette p) {
    final scan = _scan!;
    final selected = _selected.length;
    Widget line(String label, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${uiCopy(context, label)}: $value',
              style: TextStyle(fontSize: 12.5, color: p.secondary),
            ),
          );
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _box(
              p,
              Row(
                key: const Key('scanner-ai-warning'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.alertOrange,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: UiText(
                      'AI can misread handwriting. Check every medicine name and strength against your prescription before importing.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                  ),
                ],
              ),
              fill: AppColors.alertOrange.withValues(alpha: 0.10),
              border: AppColors.alertOrange.withValues(alpha: 0.35),
              radius: 14,
            ),
            const SizedBox(height: 14),
            _box(
              p,
              Column(
                key: const Key('scanner-summary'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText(
                    legibilityLabel(scan.legibility),
                    key: const Key('scanner-legibility'),
                    style: mono(
                      10.5,
                      FontWeight.w800,
                      scan.legibility == 'clear'
                          ? AppColors.neonGreen
                          : AppColors.alertOrange,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    scan.diagnosis.isEmpty
                        ? uiCopy(context, 'Prescription')
                        : scan.diagnosis,
                    key: const Key('scanner-diagnosis'),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  line('Doctor', scan.doctorName),
                  line('Clinic', scan.clinic),
                  line('Patient', scan.patientName),
                  line('Date', scan.date),
                  line('Vitals', scan.vitals),
                ],
              ),
              radius: 18,
            ),
            for (final (i, w) in scan.warnings.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '• $w',
                  key: Key('scanner-warning-$i'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.alertOrange,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            UiText(
              'MEDICINES FOUND (${scan.medicines.length})',
              key: const Key('scanner-med-count'),
              style: mono(11.5, FontWeight.w800, p.secondary),
            ),
            const SizedBox(height: 4),
            UiText(
              'Tick the ones to add. Medicines marked "Check" start unticked.',
              style: TextStyle(fontSize: 11.5, color: p.secondary),
            ),
            const SizedBox(height: 10),
            for (final (i, m) in scan.medicines.indexed) _medicine(i, m, p),
            if (scan.advice.isNotEmpty) ...[
              _box(
                p,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      'ADVICE WRITTEN ON THE PAGE',
                      style: mono(10, FontWeight.w800, p.secondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      scan.advice,
                      style: TextStyle(fontSize: 13, color: p.text),
                    ),
                  ],
                ),
                radius: 14,
              ),
              const SizedBox(height: 12),
            ],
            GestureDetector(
              key: const Key('scanner-transcript-toggle'),
              onTap: () => setState(() => _showTranscript = !_showTranscript),
              child: Row(
                children: [
                  Icon(
                    _showTranscript ? Icons.expand_less : Icons.expand_more,
                    color: AppColors.cyberCyan,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: UiText(
                      'What the AI read, line by line',
                      style: mono(11, FontWeight.w800, AppColors.cyberCyan),
                    ),
                  ),
                ],
              ),
            ),
            if (_showTranscript)
              Container(
                key: const Key('scanner-transcript'),
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.isDark ? Colors.black : const Color(0xFFF5F7FA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  scan.transcript.isEmpty
                      ? uiCopy(context, '(no text returned)')
                      : scan.transcript,
                  style: mono(10.5, FontWeight.w400, p.text),
                ),
              ),
            const SizedBox(height: 10),
            UiText(
              'No interaction or dose check is made. Ask your doctor or pharmacist about doses and interactions.',
              key: const Key('scanner-no-check'),
              style: TextStyle(fontSize: 11.5, color: p.secondary),
            ),
            const SizedBox(height: 14),
            Opacity(
              opacity: selected == 0 ? 0.45 : 1,
              child: GestureDetector(
                key: const Key('scanner-import'),
                onTap: selected == 0 || _importing
                    ? null
                    : () => _import(store),
                child: Container(
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.neonGreen, Color(0xFF0BBF6E)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.neonGreen.withValues(alpha: 0.4),
                        blurRadius: 10,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.download_rounded, color: Colors.white),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: UiText(
                            selected == 0
                                ? 'Tick a medicine to import'
                                : widget.patient != null
                                ? 'Import $selected selected'
                                : 'Import $selected selected to My Schedule',
                            key: const Key('scanner-selected-count'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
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
    ];
  }

  Widget _medicine(int i, ScannedMedicine m, Palette p) {
    final displayName = medicineText(context, m.name);
    final flagged = m.needsCheck;
    final color = flagged ? AppColors.alertOrange : AppColors.neonGreen;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _box(
        p,
        Column(
          key: Key('scanner-med-$i'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  key: Key('scanner-check-$i'),
                  onTap: () => setState(() => m.selected = !m.selected),
                  child: Icon(
                    m.selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 26,
                    color: m.selected ? AppColors.neonGreen : p.secondary,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: MedicineFormIcon(
                      form: m.form,
                      color: AppColors.primaryRed,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      if (displayName != m.name)
                        Text(
                          m.name,
                          style: TextStyle(fontSize: 12, color: p.secondary),
                        ),
                      Text(
                        [
                          if (m.dosage.isNotEmpty) m.dosage,
                          if (m.frequencyText.isNotEmpty) m.frequencyText,
                        ].join(' • '),
                        style: TextStyle(fontSize: 12.5, color: p.secondary),
                      ),
                      Text(
                        [
                          uiCopy(context, m.timing.value),
                          if (m.duration.isNotEmpty) m.duration,
                        ].join(' • '),
                        style: mono(10.5, FontWeight.bold, AppColors.neonGreen),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  key: Key('scanner-edit-$i'),
                  onTap: () => _edit(m),
                  child: Icon(Icons.edit_outlined, color: p.secondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  key: Key('scanner-badge-$i'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: UiText(
                    flagged ? 'CHECK' : 'READ OK',
                    style: mono(9, FontWeight.w800, color),
                  ),
                ),
                const SizedBox(width: 8),
                UiText(
                  'Read confidence: ${(m.confidence * 100).round()}%',
                  style: mono(9.5, FontWeight.bold, p.secondary),
                ),
                if (m.slots.isNotEmpty || m.asNeeded) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: UiText(
                      m.asNeeded ? 'Only when needed' : m.slots.join(', '),
                      overflow: TextOverflow.ellipsis,
                      style: mono(9.5, FontWeight.w500, p.secondary),
                    ),
                  ),
                ],
              ],
            ),
            if (m.checkReason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  m.checkReason,
                  key: Key('scanner-reason-$i'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.alertOrange,
                  ),
                ),
              ),
            if (m.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  m.notes,
                  style: mono(10.5, FontWeight.w500, p.secondary),
                ),
              ),
          ],
        ),
        border: flagged ? AppColors.alertOrange.withValues(alpha: 0.4) : null,
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 28)
      ..lineTo(0, 0)
      ..lineTo(28, 0);
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.cyberCyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

typedef _Edit = ({
  String name,
  String dosage,
  String frequency,
  String duration,
  List<String>? slots,
});

/// "Correct this medicine": owns its text controllers so they are disposed with the dialog.
class _EditDialog extends StatefulWidget {
  const _EditDialog(this.m, {required this.canSchedule});

  final ScannedMedicine m;
  final bool canSchedule;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _name = TextEditingController(text: widget.m.name);
  late final _dose = TextEditingController(text: widget.m.dosage);
  late final _freq = TextEditingController(text: widget.m.frequencyText);
  late final _duration = TextEditingController(text: widget.m.duration);
  late final _slots = widget.m.slots.toSet();
  bool _slotsEdited = false;

  @override
  void dispose() {
    for (final c in [_name, _dose, _freq, _duration]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(String label, TextEditingController c, Key key) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0x14767680),
        borderRadius: BorderRadius.circular(10),
      ),
      child: TextField(
        key: key,
        controller: c,
        decoration: InputDecoration(
          labelText: uiCopy(context, label),
          border: InputBorder.none,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const UiText('Correct this medicine'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _field('Name', _name, const Key('scanner-edit-name')),
          _field(
            'Strength (e.g. 500 mg)',
            _dose,
            const Key('scanner-edit-dose'),
          ),
          _field(
            'How often (e.g. 1-0-1, OD, TDS, SOS)',
            _freq,
            const Key('scanner-edit-freq'),
          ),
          _field('For how long', _duration, const Key('scanner-edit-duration')),
          if (widget.canSchedule) ...[
            const UiText('Reminder times'),
            Wrap(
              spacing: 6,
              children: [
                for (final slot in kSlotOrder)
                  FilterChip(
                    key: Key('scanner-edit-slot-$slot'),
                    label: UiText(slot),
                    selected: _slots.contains(slot),
                    onSelected: (selected) => setState(() {
                      _slotsEdited = true;
                      if (selected) {
                        _slots.add(slot);
                      } else {
                        _slots.remove(slot);
                      }
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        key: const Key('scanner-edit-cancel'),
        onPressed: () => Navigator.of(context).pop(),
        child: const UiText('Cancel'),
      ),
      TextButton(
        key: const Key('scanner-edit-save'),
        onPressed: () => Navigator.of(context).pop((
          name: _name.text.trim(),
          dosage: _dose.text.trim(),
          frequency: _freq.text.trim(),
          duration: _duration.text.trim(),
          slots: _slotsEdited ? _slots.toList() : null,
        )),
        child: const UiText(
          'Save',
          style: TextStyle(color: AppColors.primaryRed),
        ),
      ),
    ],
  );
}
