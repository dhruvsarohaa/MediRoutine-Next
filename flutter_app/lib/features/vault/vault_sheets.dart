import 'package:file_picker/file_picker.dart';
import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_client.dart';
import '../../core/platform/vault_files.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/medical_document.dart';
import '../../store/app_store.dart';
import 'vault_api.dart';
import 'vault_patient_picker.dart';
import 'vault_import.dart';

/// Shares text through the platform share sheet (`RealLifeActivityView` / UIActivityViewController
/// on iOS). Replaceable in tests. On web this uses the browser's Web Share API where it exists.
Future<void> Function(String text) shareText = (text) =>
    SharePlus.instance.share(ShareParams(text: text));

Future<void> showAddRecordSheet(BuildContext context, {String? patient}) =>
    showIosSheet(context, (_) => AddRecordSheet(patient: patient));
Future<void> showRecordDetailSheet(
  BuildContext context,
  MedicalDocument d, {
  FamilyVaultRecord? shared,
}) => showIosSheet(
  context,
  (_) => RecordDetailSheet(document: d, shared: shared),
);
// MARK: - Add Medical Record (:567-648)

class AddRecordSheet extends StatefulWidget {
  const AddRecordSheet({super.key, this.patient});

  final String? patient;

  @override
  State<AddRecordSheet> createState() => _AddRecordSheetState();
}

class _AddRecordSheetState extends State<AddRecordSheet> {
  final _title = TextEditingController();
  final _lab = TextEditingController();
  final _summary = TextEditingController();
  final _tags = TextEditingController();
  DocumentCategory _category = DocumentCategory.labReport;
  late DateTime _date = context.read<AppStore>().now;
  late String _patient =
      widget.patient ?? context.read<AppStore>().personalVaultPatientId ?? '';

  @override
  void dispose() {
    for (final c in [_title, _lab, _summary, _tags]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final tags = _tags.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    final store = context.read<AppStore>();
    final person = VaultPatientPicker.member(store, _patient);
    store.addMedicalDocument(
      MedicalDocument(
        title: _title.text.trim(),
        category: _category,
        doctorOrLabName: _lab.text.isEmpty ? 'Self Logged' : _lab.text,
        date: _date,
        summary: _summary.text.trim(),
        patientName: person?.name ?? store.userName,
        patientId: person?.id,
        tags: tags,
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);

    InputDecoration deco(String hint) => InputDecoration(
      hintText: uiCopy(context, hint),
      hintStyle: TextStyle(color: p.secondary.withValues(alpha: 0.5)),
      border: InputBorder.none,
      isDense: true,
      contentPadding: EdgeInsets.zero,
    );

    Widget pickerRow<T>({
      required Key key,
      required String label,
      required String shown,
      required List<PopupMenuEntry<T>> items,
      required ValueChanged<T> onSelected,
    }) => Row(
      children: [
        Expanded(
          child: UiText(label, style: TextStyle(fontSize: 17, color: p.text)),
        ),
        PopupMenuButton<T>(
          key: key,
          onSelected: onSelected,
          itemBuilder: (_) => items,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              UiText(
                shown,
                style: const TextStyle(fontSize: 17, color: Color(0xFF007AFF)),
              ),
              const Icon(Icons.unfold_more, size: 18, color: Color(0xFF007AFF)),
            ],
          ),
        ),
      ],
    );

    return IosSheetScaffold(
      title: 'Add Medical Record',
      leading: SheetPillButton(
        label: 'Cancel',
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 4),
        children: [
          FormSection(
            header: 'Document Details',
            children: [
              TextField(
                key: const Key('rec-title'),
                controller: _title,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 17, color: p.text),
                decoration: deco('Report Title (e.g. HbA1c Blood Test)'),
              ),
              pickerRow<DocumentCategory>(
                key: const Key('rec-category'),
                label: 'Category',
                shown: _category.value,
                items: [
                  for (final c in DocumentCategory.values)
                    PopupMenuItem(value: c, child: UiText(c.value)),
                ],
                onSelected: (c) => setState(() => _category = c),
              ),
              TextField(
                key: const Key('rec-lab'),
                controller: _lab,
                style: TextStyle(fontSize: 17, color: p.text),
                decoration: deco('Doctor or Diagnostic Lab Name'),
              ),
              Row(
                children: [
                  Expanded(
                    child: UiText(
                      'Document Date',
                      style: TextStyle(fontSize: 17, color: p.text),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('rec-date'),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(1990),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _date = picked);
                    },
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
              VaultPatientPicker(
                key: const Key('rec-patient'),
                store: store,
                value: _patient,
                onChanged: (id) => setState(() => _patient = id),
              ),
            ],
          ),
          FormSection(
            header: 'Clinical Findings & Summary',
            children: [
              SizedBox(
                height: 80,
                child: TextField(
                  key: const Key('rec-summary'),
                  controller: _summary,
                  maxLines: null,
                  expands: true,
                  style: TextStyle(fontSize: 17, color: p.text),
                  decoration: deco(''),
                ),
              ),
              TextField(
                key: const Key('rec-tags'),
                controller: _tags,
                style: TextStyle(fontSize: 17, color: p.text),
                decoration: deco('Tags (comma separated)'),
              ),
            ],
          ),
          GradientActionButton(
            key: const Key('rec-save'),
            label: 'Save to Medical Vault',
            enabled: _title.text.trim().isNotEmpty,
            onTap: _save,
          ),
        ],
      ),
    );
  }
}

// MARK: - Record Details (:651-788)

class RecordDetailSheet extends StatefulWidget {
  const RecordDetailSheet({super.key, required this.document, this.shared});

  final MedicalDocument document;
  final FamilyVaultRecord? shared;

  @override
  State<RecordDetailSheet> createState() => _RecordDetailSheetState();
}

class _RecordDetailSheetState extends State<RecordDetailSheet> {
  late FamilyVaultRecord? _shared = widget.shared;
  bool _busy = false;
  String? _error;

  Future<void> _act(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Could not complete this action. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareFamily(String family, String patientId) async {
    final store = context.read<AppStore>();
    final api = VaultApi(context.read<ApiClient>());
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const UiText('Share with family?'),
        content: const UiText(
          'People connected to this family can view and download this record and generate a QR for it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const UiText('Cancel'),
          ),
          TextButton(
            key: const Key('vault-family-confirm'),
            onPressed: () => Navigator.pop(dialog, true),
            child: const UiText('Share record'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || store.sync.familyCode != family) return;
    await _act(() async {
      await api.shareFamily(family, widget.document, patientId);
      store.sync.signalVaultChange(family);
      if (mounted) {
        setState(() => _shared = (document: widget.document, canUnshare: true));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final d = widget.document;
    final store = context.watch<AppStore>();
    final family = store.sync.familyCode;
    final local = store.medicalDocuments.any((record) => record.id == d.id);
    final patientId = store.vaultPatientId(d);
    final canAssign =
        local && _shared == null && store.familyMembers.isNotEmpty;
    final card = p.isDark ? const Color(0xFF1C1C1E) : Colors.white;

    Widget box({required Widget child}) => Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );

    return IosSheetScaffold(
      title: 'Record Details',
      leading: SheetPillButton(
        label: 'Close',
        onTap: () => Navigator.of(context).pop(),
      ),
      trailing: GestureDetector(
        key: const Key('record-share'),
        onTap: () => shareText(
          'MediRoutine Medical Report: ${d.title}\nDoctor: ${d.doctorOrLabName}\nDate: ${d.formattedDate}\nFindings: ${d.summary}',
        ),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
          child: Icon(Icons.ios_share, size: 20, color: p.text),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          box(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: UiText(
                        d.category.value.toUpperCase(),
                        style: mono(11, FontWeight.w800, AppColors.primaryRed),
                      ),
                    ),
                    UiText(
                      d.formattedDate,
                      style: mono(12, FontWeight.w600, p.secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  d.title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 8),
                UiText(
                  '${d.doctorOrLabName} • Patient: ${d.patientName}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.secondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          box(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UiText(
                  'CLINICAL SUMMARY',
                  style: mono(11, FontWeight.w800, p.secondary),
                ),
                const SizedBox(height: 8),
                Text(
                  d.summary,
                  style: TextStyle(fontSize: 15, height: 1.3, color: p.text),
                ),
              ],
            ),
          ),
          if (d.keyMetrics.isNotEmpty) ...[
            const SizedBox(height: 18),
            box(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiText(
                    'TELEMETRY BIOMARKERS',
                    style: mono(11, FontWeight.w800, p.secondary),
                  ),
                  const SizedBox(height: 12),
                  for (final e in d.keyMetrics.entries) ...[
                    Row(
                      children: [
                        Expanded(
                          child: UiText(
                            e.key,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: p.text,
                            ),
                          ),
                        ),
                        UiText(
                          e.value,
                          style: mono(14, FontWeight.bold, AppColors.neonGreen),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Divider(
                      height: 1,
                      color: p.secondary.withValues(alpha: 0.25),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ],
          if (d.rawClinicalReportText.isNotEmpty) ...[
            const SizedBox(height: 18),
            box(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: UiText(
                          'Saved report text',
                          style: mono(11, FontWeight.w800, p.secondary),
                        ),
                      ),
                      if (d.fileName != null)
                        Flexible(
                          child: UiText(
                            '📎 ${d.fileName} (${d.fileSizeString})',
                            overflow: TextOverflow.ellipsis,
                            style: mono(
                              10,
                              FontWeight.w600,
                              AppColors.cyberCyan,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.secondary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: UiText(
                        d.rawClinicalReportText,
                        style: mono(
                          11,
                          FontWeight.normal,
                          p.text,
                        ).copyWith(height: 1.4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          if (canAssign)
            VaultPatientPicker(
              key: const Key('record-patient'),
              store: store,
              value: patientId ?? VaultPatientPicker.unassigned,
              onChanged: (id) {
                final member = VaultPatientPicker.member(store, id);
                if (member != null) store.assignVaultPatient(d, member);
              },
            ),
          if (d.hasAttachment)
            TextButton(
              key: const Key('record-save-original'),
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                      final api = family == null
                          ? null
                          : VaultApi(context.read<ApiClient>());
                      final file = local
                          ? (
                              name: d.fileName!,
                              bytes: await readVaultFile(d.id),
                            )
                          : await api!.familyFile(family!, d.id);
                      if (!mounted) return;
                      await FilePicker.saveFile(
                        fileName: file.name,
                        bytes: file.bytes,
                      );
                    }),
              child: const UiText('Save original file'),
            )
          else ...[
            if (d.fileName != null) ...[
              const SizedBox(height: 8),
              const UiText(
                'The original file was never saved. This entry contains its saved details.',
              ),
            ],
            if (local && _shared == null)
              TextButton(
                key: const Key('record-attach-original'),
                onPressed: _busy
                    ? null
                    : () => _act(() async {
                        final file = await pickVaultFile();
                        if (file == null || !mounted) return;
                        await saveVaultFile(d.id, file.bytes);
                        store.attachVaultFile(
                          d,
                          file.name,
                          formatFileSize(file.bytes.length),
                        );
                      }),
                child: const UiText('Attach original file'),
              ),
          ],
          if (family != null && _shared != null) ...[
            const SizedBox(height: 8),
            const UiText('Shared with family'),
            if (_shared!.canUnshare)
              TextButton(
                key: const Key('record-unshare-family'),
                onPressed: _busy
                    ? null
                    : () {
                        final navigator = Navigator.of(context);
                        _act(() async {
                          await VaultApi(context.read<ApiClient>())
                              .unshareFamily(family, d.id);
                          store.sync.signalVaultChange(family);
                          if (mounted) {
                            if (local) {
                              setState(() => _shared = null);
                            } else {
                              navigator.pop();
                            }
                          }
                        });
                      },
                child: const UiText('Stop sharing with family'),
              ),
          ] else if (family != null && local) ...[
            if (patientId == null)
              const Padding(
                padding: EdgeInsets.all(8),
                child: UiText(
                  'Choose the patient before sharing this record with family.',
                ),
              ),
            TextButton(
              key: const Key('record-share-family'),
              onPressed: _busy || patientId == null
                  ? null
                  : () => _shareFamily(family, patientId),
              child: const UiText('Share with family'),
            ),
          ],
          if (_error case final error?)
            UiText(error, style: const TextStyle(color: AppColors.primaryRed)),
        ],
      ),
    );
  }
}
