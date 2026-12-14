import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<File> _vaultFile(String id) async {
  if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id)) {
    throw ArgumentError('Invalid Vault record ID');
  }
  final root = await getApplicationSupportDirectory();
  return File('${root.path}/vault/$id');
}

Future<void> saveVaultFile(String id, Uint8List bytes) async {
  final file = await _vaultFile(id);
  await file.parent.create(recursive: true);
  final temporary = File('${file.path}.tmp');
  await temporary.writeAsBytes(bytes, flush: true);
  await temporary.rename(file.path);
}

Future<Uint8List> readVaultFile(String id) async =>
    (await _vaultFile(id)).readAsBytes();
