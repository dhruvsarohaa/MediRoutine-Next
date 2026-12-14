import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/platform/vault_files.dart';

/// Apple `ByteCountFormatter(.file)` style (decimal units): "432 KB", "1.4 MB".
String formatFileSize(int bytes) {
  if (bytes < 1000) return '$bytes bytes';
  if (bytes < 1000 * 1000) return '${(bytes / 1000).round()} KB';
  if (bytes < 1000 * 1000 * 1000) {
    return '${(bytes / 1e6).toStringAsFixed(bytes < 10e6 ? 1 : 0)} MB';
  }
  return '${(bytes / 1e9).toStringAsFixed(1)} GB';
}

typedef PickedVaultFile = ({String name, Uint8List bytes});

Future<PickedVaultFile?> pickVaultFile() async {
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty) return null;
  final file = files.first;
  final size = await file.length();
  if (size != null && size > maxVaultFileBytes) {
    throw const ApiException('Choose a file that is 16 MB or smaller.');
  }
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty || bytes.length > maxVaultFileBytes) {
    throw const ApiException(
      'Choose a nonempty file that is 16 MB or smaller.',
    );
  }
  return (name: file.name, bytes: bytes);
}
