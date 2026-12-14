export 'vault_files_unavailable.dart'
    if (dart.library.io) 'vault_files_io.dart';

const maxVaultFileBytes = 16 * 1024 * 1024;
