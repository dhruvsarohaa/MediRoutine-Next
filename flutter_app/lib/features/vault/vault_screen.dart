import 'dart:async';
import 'dart:typed_data';

import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/platform/haptics.dart';
import '../../core/platform/vault_files.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pill_button.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/medical_document.dart';
import '../../store/app_store.dart';
import '../../store/signatures.dart';
import 'vault_api.dart';
import 'vault_beam_sheet.dart';
import 'vault_import.dart';
import 'vault_patient_picker.dart';
import 'vault_sheets.dart';

extension DocumentCategoryIcon on DocumentCategory {
  /// `DocumentCategory.iconName` (Models.swift:297-305), nearest Material icons.
  IconData get icon => switch (this) {
    DocumentCategory.prescription => Icons.description,
    DocumentCategory.labReport => Icons.science,
    DocumentCategory.diagnosticScan => Icons.monitor_heart,
    DocumentCategory.dischargeSummary => Icons.newspaper,
    DocumentCategory.vaccineCertificate => Icons.verified,
  };
}

/// Swift `String.capitalized`: first letter of every word upper-case, the rest lower-case.
String swiftCapitalized(String s) => s
    .split(' ')
    .map(
      (w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase(),
    )
    .join(' ');

/// Builds the document the Swift file importer creates (MedicalHistoryVaultView.swift:281-323),
/// with the over-claiming wording softened (your Q6 decision):
/// - "Imported Health Archive (NABL Lab)" -> "Imported Document"
/// - summary "...parsed, cryptographically verified, and archived into encrypted vault." -> "...was added to your vault on this device."
/// - tags "Imported, PDF, Verified" -> "Imported, PDF"; metrics drop "Integrity: SHA-256"
/// - report text drops "Integrity: SHA-256 Verified Medical Record" and the ISO 15189 claim.
MedicalDocument documentFromImportedFile({
  required String fileName,
  required int sizeBytes,
  required DateTime now,
  String patientName = '',
  String? patientId,
  bool hasAttachment = false,
}) {
  final fileSize = formatFileSize(sizeBytes);
  final stem = fileName
      .replaceFirst(RegExp(r'\.[^.]+$'), '')
      .replaceAll('_', ' ')
      .trim();
  final cleanTitle = stem.isEmpty ? fileName : swiftCapitalized(stem);
  final lower = fileName.toLowerCase();
  final isScan =
      lower.contains('scan') ||
      lower.contains('xray') ||
      lower.contains('echo');
  return MedicalDocument(
    title: cleanTitle,
    category:
        lower.contains('prescription') ||
            lower.startsWith('rx.') ||
            lower.startsWith('rx_')
        ? DocumentCategory.prescription
        : isScan
        ? DocumentCategory.diagnosticScan
        : DocumentCategory.labReport,
    doctorOrLabName: 'Imported Document',
    date: now,
    summary:
        "Digital medical document '$fileName' was added to your vault on this device.",
    patientName: patientName,
    patientId: patientId,
    tags: ['Imported', if (lower.endsWith('.pdf')) 'PDF'],
    isFlaggedForDoctorShift: true,
    keyMetrics: {'Status': 'Archived', 'Source': 'Device files'},
    rawClinicalReportText:
        'DOCUMENT IMPORTED FROM DEVICE STORAGE:\nFile: $fileName\nFilesize: $fileSize\n'
        'Date Archived: ${DateFormat.yMMMMEEEEd().add_jm().format(now)}\n\n'
        'This file was added to the vault as-is. Its contents have not been read or checked by the app.',
    fileName: fileName,
    fileSizeString: fileSize,
    hasAttachment: hasAttachment,
  );
}

/// Vault tab, ported from `MedicalHistoryVaultView` (Views/MedicalHistoryVaultView.swift:3-331).
/// Number of times the screen's `build` ran; tests use it to prove unrelated store changes do not rebuild it.
@visibleForTesting
int debugVaultBuilds = 0;

class VaultScreen extends StatefulWidget {
  const VaultScreen({
    super.key,
    this.pickFile,
    this.writeFile = saveVaultFile,
    this.initialPatient,
    this.initialCategory,
    this.initialQuery = '',
    this.openMatch = false,
    this.importOnOpen = false,
  });

  /// Replaces the system file chooser in tests.
  final Future<PickedVaultFile?> Function()? pickFile;
  final Future<void> Function(String id, Uint8List bytes) writeFile;
  final String? initialPatient;
  final DocumentCategory? initialCategory;
  final String initialQuery;
  final bool openMatch;
  final bool importOnOpen;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  late DocumentCategory? _category = widget.initialCategory;
  late final _search = TextEditingController(text: widget.initialQuery);
  late String _patient = widget.initialPatient ?? VaultPatientPicker.all;
  late bool _openMatch = widget.openMatch;
  String? _family;
  String? _familyVersion;
  String? _familyError;
  bool _loadingFamily = false;
  bool _importing = false;
  bool _sharingFamily = false;
  int _refreshGeneration = 0;
  List<FamilyVaultRecord> _familyDocs = [];

  Palette get _p => Palette.of(context);

  @override
  void initState() {
    super.initState();
    if (widget.importOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_import(context.read<AppStore>()));
        }
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// `filteredDocuments` (:14-23).
  List<MedicalDocument> _filtered(List<MedicalDocument> documents) {
    return documents
        .where(
          (doc) =>
              (_category == null || doc.category == _category) &&
              doc.matchesVaultQuery(_search.text),
        )
        .toList();
  }

  Future<void> _refreshFamily(String code) async {
    if (!mounted || context.read<AppStore>().sync.familyCode != code) {
      return;
    }
    final generation = ++_refreshGeneration;
    setState(() {
      _loadingFamily = true;
      _familyError = null;
    });
    try {
      final records = await VaultApi(context.read<ApiClient>())
          .listFamily(code);
      if (mounted && _family == code && generation == _refreshGeneration) {
        setState(() => _familyDocs = records);
      }
    } on Object {
      if (mounted && _family == code && generation == _refreshGeneration) {
        setState(() {
          _familyDocs = [];
          _familyError =
              'Could not load family records. Tap refresh to try again.';
        });
      }
    } finally {
      if (mounted && _family == code && generation == _refreshGeneration) {
        setState(() => _loadingFamily = false);
      }
    }
  }

  Future<void> _shareRecords(
    AppStore store,
    String family,
    String patient,
    List<MedicalDocument> docs,
  ) async {
    if (_sharingFamily || docs.isEmpty) return;
    final api = VaultApi(context.read<ApiClient>());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const UiText('Share records with family?'),
        content: UiText(
          'Family members will be able to view, download and generate a QR for ${docs.length} saved records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const UiText('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const UiText('Share records'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || family != store.sync.familyCode) {
      return;
    }
    setState(() => _sharingFamily = true);
    var saved = 0;
    try {
      for (final doc in docs) {
        if (!mounted || family != store.sync.familyCode) break;
        await api.shareFamily(family, doc, patient);
        saved++;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: UiText('$saved records shared with family.')),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiText(
              '$saved of ${docs.length} records shared. Refresh and try again for the remaining records.',
            ),
          ),
        );
      }
    } finally {
      if (saved > 0) store.sync.signalVaultChange(family);
      if (mounted) {
        setState(() => _sharingFamily = false);
        await _refreshFamily(family);
      }
    }
  }

  Future<void> _import(AppStore store) async {
    if (_importing) return;
    final patient = _patient == VaultPatientPicker.all
        ? store.personalVaultPatientId ?? ''
        : _patient;
    final family = store.sync.familyCode;
    bool sameScope() =>
        family == store.sync.familyCode &&
        store.isVaultPatientAvailable(patient);
    if (!sameScope()) return;
    Haptics.medium();
    setState(() => _importing = true);
    final person = VaultPatientPicker.member(store, patient);
    try {
      final picked = await (widget.pickFile ?? pickVaultFile)();
      if (picked == null || !mounted || !sameScope()) return;
      final document = documentFromImportedFile(
        fileName: picked.name,
        sizeBytes: picked.bytes.length,
        now: store.now,
        patientName: person?.name ?? store.userName,
        patientId: patient,
        hasAttachment: true,
      );
      await widget.writeFile(document.id, picked.bytes);
      if (!mounted || !sameScope()) return;
      store.addMedicalDocument(document);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: UiText(
              error is ApiException
                  ? error.message
                  : 'Could not save the original file. Try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openRecord(MedicalDocument doc, String? family) async {
    await showRecordDetailSheet(
      context,
      doc,
      shared: _familyDocs.where((row) => row.document.id == doc.id).firstOrNull,
    );
    if (family != null) await _refreshFamily(family);
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppStore, int>((s) => s.vaultSignature);
    final family = context.select<AppStore, String?>((s) => s.sync.familyCode);
    final revision = context.select<AppStore, String?>(
      (s) => s.sync.vaultVersion,
    );
    context.select<AppStore, int>(
      (s) => Object.hash(
        s.personalVaultPatientId,
        Object.hashAll(
          s.familyMembers.map(
            (person) => Object.hash(person.id, s.memberPickerLabel(person)),
          ),
        ),
      ),
    );
    final store = context.read<AppStore>();
    final familyChanged = family != _family;
    if (familyChanged) {
      _family = family;
      _refreshGeneration++;
      _familyDocs = [];
      _familyError = null;
      _loadingFamily = false;
    }
    final refreshPending =
        family != null && (familyChanged || revision != _familyVersion);
    if (family != null && refreshPending) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_refreshFamily(family)),
      );
    }
    _familyVersion = revision;
    final all = {
      for (final row in _familyDocs) row.document.id: row.document,
      for (final doc in store.medicalDocuments) doc.id: doc,
    }.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    final patientDocs = _patient == VaultPatientPicker.all
        ? all
        : all
              .where((doc) => store.vaultRecordBelongsTo(doc, _patient))
              .toList();
    debugVaultBuilds++;
    final p = _p;
    final docs = _filtered(patientDocs);
    if (_openMatch && !refreshPending && !_loadingFamily) {
      _openMatch = false;
      if (docs.length == 1 && _familyError == null) {
        final expectedPatient = _patient;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              _patient != expectedPatient ||
              store.sync.familyCode != family ||
              !store.isVaultPatientAvailable(expectedPatient) ||
              ModalRoute.of(context)?.isCurrent != true) {
            return;
          }
          unawaited(_openRecord(docs.single, family));
        });
      }
    }
    final sharedIds = _familyDocs.map((record) => record.document.id).toSet();
    final localToShare =
        family == null || VaultPatientPicker.member(store, _patient) == null
        ? <MedicalDocument>[]
        : store.medicalDocuments
              .where(
                (doc) =>
                    store.vaultPatientId(doc) == _patient &&
                    !sharedIds.contains(doc.id),
              )
              .toList();

    return Scaffold(
      backgroundColor: p.screen,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.initialPatient == null) ...[
                      UiText(
                        'Medical History Vault',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      UiText(
                        'Health records & quick sharing with your doctor',
                        style: TextStyle(fontSize: 13, color: p.secondary),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        PillButton(
                          key: const Key('vault-import'),
                          label: _importing ? 'Saving file…' : 'Import File',
                          icon: Icons.note_add_outlined,
                          foreground: p.text,
                          background: p.card,
                          onTap: () => _import(store),
                        ),
                        PillButton(
                          key: const Key('vault-add'),
                          label: 'Add',
                          icon: Icons.add,
                          foreground: Colors.white,
                          background: AppColors.primaryRed,
                          onTap: () {
                            Haptics.medium();
                            showAddRecordSheet(
                              context,
                              patient: _patient == VaultPatientPicker.all
                                  ? null
                                  : _patient,
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: VaultPatientPicker(
                            key: const Key('vault-patient'),
                            store: store,
                            value: _patient,
                            allowAll: true,
                            onChanged: (value) =>
                                setState(() => _patient = value),
                          ),
                        ),
                        if (family != null)
                          IconButton(
                            key: const Key('vault-refresh'),
                            tooltip: uiCopy(context, 'Refresh family records'),
                            onPressed: _loadingFamily
                                ? null
                                : () => _refreshFamily(family),
                            icon: const Icon(Icons.refresh),
                          ),
                      ],
                    ),
                    if (_familyError case final message?)
                      UiText(message, style: TextStyle(color: p.secondary)),
                    if (family != null &&
                        localToShare.isNotEmpty &&
                        !_sharingFamily)
                      TextButton(
                        key: const Key('vault-share-profile-records'),
                        onPressed: () => _shareRecords(
                          store,
                          family,
                          _patient,
                          localToShare,
                        ),
                        child: const UiText('Share saved records with family'),
                      ),
                    if (_sharingFamily) const UiText('Sharing records…'),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Sub navigation (:80-110)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        key: const Key('vault-find-doctors'),
                        onTap: () {
                          Haptics.light();
                          store.selectedTab = 2;
                        },
                        child: Container(
                          height: 38,
                          decoration: BoxDecoration(
                            color: p.secondary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(100),
                          ),
                          alignment: Alignment.center,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.medical_services_outlined,
                                  size: 14,
                                  color: p.text,
                                ),
                                const SizedBox(width: 6),
                                UiText(
                                  'Find Doctors',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: p.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.primaryRed,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.folder,
                                size: 14,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                              UiText(
                                'Vault (${store.medicalDocuments.length})',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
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
              const SizedBox(height: 18),
              _transmissionCard(context),
              const SizedBox(height: 18),
              // Search (:170-188)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: p.isDark ? const Color(0xFF161C2C) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.search, color: p.secondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const Key('vault-search'),
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.text,
                        ),
                        decoration: InputDecoration(
                          hintText: uiCopy(
                            context,
                            'Search reports, doctors, blood tests, X-rays...',
                          ),
                          hintStyle: TextStyle(
                            color: p.secondary.withValues(alpha: 0.5),
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 11,
                          ),
                        ),
                      ),
                    ),
                    if (_search.text.isNotEmpty)
                      GestureDetector(
                        onTap: () => setState(_search.clear),
                        child: Icon(Icons.cancel, color: p.secondary, size: 18),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              // Category filters (:191-230)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    _catPill(
                      key: const Key('cat-all'),
                      label: 'All Records (${patientDocs.length})',
                      selected: _category == null,
                      onTap: () => setState(() => _category = null),
                    ),
                    for (final c in DocumentCategory.values) ...[
                      const SizedBox(width: 8),
                      _catPill(
                        key: Key('cat-${c.name}'),
                        icon: c.icon,
                        label: c.value,
                        selected: _category == c,
                        onTap: () => setState(() => _category = c),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              // Records (:233-255)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: docs.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(top: 30),
                        child: Column(
                          children: [
                            Icon(
                              Icons.find_in_page_outlined,
                              size: 40,
                              color: p.secondary.withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: 12),
                            UiText(
                              'No medical records found',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 12),
                            UiText(
                              'Add prescriptions, blood tests, or diagnostic imaging to build your vault.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: p.secondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          for (final (i, d) in docs.indexed) ...[
                            if (i > 0) const SizedBox(height: 14),
                            DocumentRowCard(
                              key: ValueKey(d.id),
                              doc: d,
                              onTap: () => _openRecord(d, family),
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _catPill({
    Key? key,
    IconData? icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final p = _p;
    final fg = selected ? Colors.white : p.text;
    return GestureDetector(
      key: key,
      onTap: () {
        onTap();
        Haptics.light();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primaryRed
              : (p.isDark ? const Color(0xFF1A2234) : Colors.white),
          borderRadius: BorderRadius.circular(100),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: 5),
            ],
            UiText(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Doctor-shift card (:113-167)
  Widget _transmissionCard(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(18),
      decoration: liquidGlassDecoration(radius: 16, dark: p.isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: p.accentSurface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.assignment_returned_outlined,
                  size: 24,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      'SHIFTING DOCTORS?',
                      style: mono(11, FontWeight.w800, p.secondary),
                    ),
                    const SizedBox(height: 4),
                    UiText(
                      '1-Tap Medical History Beam',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    UiText(
                      'Share saved prescriptions, reports and original files with a temporary QR code.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                        color: p.secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GestureDetector(
            key: const Key('vault-transfer'),
            onTap: () {
              Haptics.warning();
              showIosSheet<void>(
                context,
                (_) => VaultBeamSheet(
                  patient: _patient == VaultPatientPicker.all ? null : _patient,
                  familyRecords: _familyDocs,
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: p.accentSurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.qr_code_scanner,
                    size: 16,
                    color: AppColors.primaryRed,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: UiText(
                      'Generate medical history QR',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryRed,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward,
                    size: 14,
                    color: AppColors.primaryRed,
                    weight: 700,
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

/// `DocumentRowCard` (:334-410). Key metrics: the first three in insertion order (Swift
/// dictionaries have no order, so the iOS order varies between launches).
class DocumentRowCard extends StatelessWidget {
  const DocumentRowCard({super.key, required this.doc, required this.onTap});

  final MedicalDocument doc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFF161C2C) : Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.primaryRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    doc.category.icon,
                    size: 22,
                    color: AppColors.primaryRed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      UiText(
                        '${doc.doctorOrLabName} • ${doc.patientName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: p.secondary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      UiText(
                        doc.formattedDate,
                        style: mono(11, FontWeight.w600, AppColors.cyberCyan),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 18, color: p.secondary),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              doc.summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: p.secondary),
            ),
            if (doc.keyMetrics.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in doc.keyMetrics.entries.take(3))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.secondary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          UiText(
                            '${e.key}:',
                            style: mono(10, FontWeight.w500, p.secondary),
                          ),
                          const SizedBox(width: 4),
                          UiText(
                            e.value,
                            style: mono(
                              10,
                              FontWeight.bold,
                              AppColors.neonGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
