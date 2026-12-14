import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../models/medical_document.dart';
import '../../store/app_store.dart';
import '../../store/vault_share_history.dart';
import 'vault_api.dart';
import 'vault_patient_picker.dart';
import 'vault_sheets.dart' show shareText;

class VaultBeamSheet extends StatefulWidget {
  const VaultBeamSheet({
    super.key,
    required this.patient,
    required this.familyRecords,
    this.generateOnOpen = false,
  });

  final String? patient;
  final List<FamilyVaultRecord> familyRecords;
  final bool generateOnOpen;

  @override
  State<VaultBeamSheet> createState() => _VaultBeamSheetState();
}

class _VaultBeamSheetState extends State<VaultBeamSheet> {
  late String _patient =
      widget.patient ?? context.read<AppStore>().personalVaultPatientId ?? '';
  bool _busy = false;
  VaultBeam? _beam;
  ActiveVaultShare? _activeShare;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.generateOnOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<AppStore>();
      final local = _localRecords(store);
      if (local.isNotEmpty ||
          (store.sync.familyCode != null && _patient.isNotEmpty)) {
        _generate(store, local);
      }
    });
  }

  List<MedicalDocument> _localRecords(AppStore store) => store.medicalDocuments
      .where((doc) => store.vaultRecordBelongsTo(doc, _patient))
      .toList();

  Future<void> _generate(AppStore store, List<MedicalDocument> local) async {
    if (_busy || !store.isVaultPatientAvailable(_patient)) return;
    final api = VaultApi(context.read<ApiClient>());
    setState(() {
      _busy = true;
      _error = null;
    });
    final patient = _patient;
    final openedFamily = store.sync.familyCode;
    final family = patient.isNotEmpty ? openedFamily : null;
    final ownerAtStart = api.owner;
    bool sameScope() =>
        mounted &&
        openedFamily == store.sync.familyCode &&
        store.isVaultPatientAvailable(patient) &&
        (ownerAtStart == null || ownerAtStart == api.owner);
    try {
      final beam = await api.createBeam(
        local: local,
        family: family,
        patientId: family == null ? null : patient,
      );
      final share = (
        code: beam.code,
        origin: api.origin,
        owner: api.owner,
        patient: patient,
        family: openedFamily,
        expires: beam.expires,
      );
      try {
        if (!sameScope()) return;
        await store.vaultShares.remember(share, store.now);
        if (!sameScope()) return;
        setState(() {
          _beam = beam;
          _activeShare = share;
        });
      } finally {
        if (_activeShare?.code != share.code) {
          await api.revokeBeam(share.code);
          await store.vaultShares.forget(share, store.now);
        }
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object {
      if (mounted) {
        setState(
          () => _error = 'Could not share all the records. Check the original files and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    final share = _activeShare;
    if (share == null || _busy) return;
    final store = context.read<AppStore>();
    final api = VaultApi(context.read<ApiClient>());
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (share.owner != api.owner) {
        throw const ApiException('The signed-in account changed.');
      }
      await api.revokeBeam(share.code);
      await store.vaultShares.forget(share, store.now);
      if (mounted) {
        setState(() {
          _beam = null;
          _activeShare = null;
        });
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'Could not revoke this link. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final p = Palette.of(context);
    final local = _localRecords(store);
    final shared = widget.familyRecords
        .map((record) => record.document)
        .where((doc) => doc.patientId == _patient);
    final included = {
      for (final doc in shared) doc.id: doc,
      for (final doc in local) doc.id: doc,
    };
    final beam = _beam;
    final canRefresh = store.sync.familyCode != null && _patient.isNotEmpty;
    final patientName =
        VaultPatientPicker.member(store, _patient)?.name ?? store.userName;

    return IosSheetScaffold(
      title: 'Medical History Beam',
      trailing: SheetPillButton(
        label: 'Close',
        bold: true,
        onTap: () => Navigator.of(context).pop(),
      ),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_busy && beam == null)
                  VaultPatientPicker(
                    key: const Key('beam-patient'),
                    store: store,
                    value: _patient,
                    onChanged: (patient) => setState(() {
                      _patient = patient;
                      _error = null;
                    }),
                  ),
                const SizedBox(height: 12),
                Text(
                  patientName,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 6),
                UiText(
                  (beam?.count ?? included.length) == 1
                      ? '1 record'
                      : '${beam?.count ?? included.length} records',
                  style: TextStyle(color: p.secondary),
                ),
                const SizedBox(height: 8),
                if (beam == null) ...[
                  const UiText(
                    'Anyone with the QR can open these records for 15 minutes.',
                  ),
                  if (included.values.any(
                    (doc) => doc.fileName != null && !doc.hasAttachment,
                  )) ...[
                    const SizedBox(height: 8),
                    const UiText(
                      'Some originals were never saved. Their saved details are included. Attach the originals in Record Details to send the files.',
                    ),
                  ],
                  if (included.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: UiText(
                        'Add a record or check Family Sync before generating a QR.',
                      ),
                    ),
                ] else ...[
                  Center(
                    child: QrImageView(
                      key: const Key('vault-qr-image'),
                      data: beam.link.toString(),
                      size: 220,
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.all(18),
                      semanticsLabel: 'QR code for shared medical records',
                    ),
                  ),
                  const SizedBox(height: 8),
                  UiText(
                    'Expires at ${DateFormat.jm(uiDateLocale(context)).format(beam.expires)}',
                  ),
                ],
              ],
            ),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: UiText(
                error,
                style: const TextStyle(color: AppColors.primaryRed),
              ),
            ),
          const SizedBox(height: 16),
          if (beam == null)
            GradientActionButton(
              key: const Key('beam-generate'),
              label: _busy ? 'Preparing records…' : 'Generate QR',
              enabled: !_busy && (included.isNotEmpty || canRefresh),
              onTap: () => _generate(store, local),
            )
          else ...[
            GradientActionButton(
              key: const Key('beam-share-link'),
              label: 'Share link',
              enabled: !_busy,
              onTap: () => shareText(beam.link.toString()),
            ),
            TextButton(
              key: const Key('beam-revoke'),
              onPressed: _busy ? null : _revoke,
              child: const UiText('Revoke link'),
            ),
          ],
        ],
      ),
    );
  }
}
