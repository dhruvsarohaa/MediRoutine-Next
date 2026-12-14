import 'dart:convert';
import 'dart:typed_data';

import '../../core/api/api_client.dart';
import '../../core/platform/vault_files.dart';
import '../../models/medical_document.dart';

typedef FamilyVaultRecord = ({MedicalDocument document, bool canUnshare});
typedef VaultDownload = ({String name, Uint8List bytes});
typedef VaultBeam = ({String code, Uri link, DateTime expires, int count});

class VaultApi {
  VaultApi(this._api, {this.readFile = readVaultFile});

  final ApiClient _api;
  final Future<Uint8List> Function(String) readFile;

  String get origin => _origin.origin;
  String? get owner => _api.authUserId?.call();

  Uri get _origin {
    final uri = Uri.tryParse(_api.configuredBaseUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const ApiException(
        'Vault sharing needs the configured HTTPS server.',
      );
    }
    return uri;
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> data) {
    _origin; // Do not send records to an HTTP or a family-published endpoint.
    return _api.postJson(
      '/vault/$path',
      data,
      timeout: const Duration(seconds: 75),
      useConfiguredServer: true,
    );
  }

  Future<List<FamilyVaultRecord>> listFamily(String family) async {
    final result = await _post('family/list', {'family': family});
    return [
      for (final row
          in (result['records'] as List).cast<Map<String, dynamic>>())
        (
          document: MedicalDocument.fromJson(
            row['document'] as Map<String, dynamic>,
          ),
          canUnshare: row['canUnshare'] == true,
        ),
    ];
  }

  Future<Map<String, dynamic>> _record(MedicalDocument doc) async => {
    'document': doc.toJson()
      ..removeWhere((key, value) => key == 'patientId' && value == ''),
    if (doc.hasAttachment) 'attachment': base64Encode(await readFile(doc.id)),
  };

  Future<void> shareFamily(
    String family,
    MedicalDocument doc,
    String patientId,
  ) async {
    final record = await _record(doc);
    (record['document'] as Map<String, dynamic>)['patientId'] = patientId;
    await _post('family/save', {'family': family, ...record});
  }

  Future<void> unshareFamily(String family, String id) async {
    await _post('family/unshare', {'family': family, 'id': id});
  }

  Future<VaultDownload> familyFile(String family, String id) async {
    final result = await _post('family/file', {'family': family, 'id': id});
    return (
      name: result['name'] as String,
      bytes: base64Decode(result['attachment'] as String),
    );
  }

  Future<VaultBeam> createBeam({
    required List<MedicalDocument> local,
    String? family,
    String? patientId,
  }) async {
    final origin = _origin;
    final result = await _post('share/begin', {
      'expected': local.length,
      'family': ?family,
      'patient': ?patientId,
    });
    final code = result['code'] as String;
    if (!RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(code)) {
      throw const ApiException('The server returned an invalid QR link.');
    }
    try {
      for (final doc in local) {
        await _post('share/upload', {'code': code, ...await _record(doc)});
      }
      final published = await _post('share/publish', {'code': code});
      return (
        code: code,
        link: origin.resolve('/vault/beam').replace(fragment: code),
        expires: DateTime.fromMillisecondsSinceEpoch(
          (published['expiresAt'] as int) * 1000,
        ),
        count: published['count'] as int,
      );
    } catch (_) {
      try {
        await revokeBeam(code);
      } catch (_) {
        // An unpublished draft is inaccessible and gets cleaned up on the server.
      }
      rethrow;
    }
  }

  Future<void> revokeBeam(String code) async {
    await _post('share/revoke', {'code': code});
  }
}
