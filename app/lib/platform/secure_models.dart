/// Data the vault screens work with. Plain Dart: filled from the Rust core by `CoreVaults`.
library;

class AndroidPickedFile {
  AndroidPickedFile({required this.token, required this.name});
  int token;
  String name;
}

class AndroidVaultEntry {
  AndroidVaultEntry({
    required this.name,
    required this.folder,
    required this.size,
    this.modifiedMs = 0,
    this.lengthUnconfirmed = false,
  });
  String name;
  bool folder;
  int size;
  /// 0 when the format keeps no dates (Cryptomator).
  int modifiedMs;
  bool lengthUnconfirmed;
}

class AndroidVaultListing {
  AndroidVaultListing({required this.entries, required this.damaged});
  List<AndroidVaultEntry> entries;
  int damaged;
}

/// High KDF cost reported before spending memory and time opening a Paranoic vault.
class AndroidVaultCost {
  const AndroidVaultCost({
    required this.memoryKib,
    required this.iterations,
    required this.lanes,
    required this.headerHash,
  });

  final int memoryKib;
  final int iterations;
  final int lanes;
  final String headerHash;

  /// Memory rounded up to whole MiB for display.
  int get memoryMb => (memoryKib + 1023) ~/ 1024;

  /// Honest lower/upper seconds estimate relative to 128 MiB × 3 passes (~1–2.5 s on phone).
  (int, int) estimatedSecondsRange() {
    final work = memoryKib * iterations;
    const baselineWork = 128 * 1024 * 3;
    final ratio = work / baselineWork;
    final low = ratio.round().clamp(1, 3600);
    final high = (ratio * 2.5).ceil().clamp(low + 1, 7200);
    return (low, high);
  }
}

/// Header details inspected before spending KDF work (vaults and `.paranoic` files).
class AndroidVaultInfo {
  const AndroidVaultInfo({required this.requiresKey, this.deviceBound = false, this.cost});
  final bool requiresKey;
  final bool deviceBound;
  final AndroidVaultCost? cost;
}

/// User-selectable Argon2id memory profile for new Paranoic vaults and `.paranoic` files.
enum AndroidKdfProfile { standard, strong }

/// Freshly generated 256-bit key card (`PRNKEY1:...`) and its QR matrix (`size` × `size`).
class AndroidGeneratedKey {
  const AndroidGeneratedKey({required this.text, required this.size, required this.modules});
  final String text;
  final int size;
  final List<bool> modules;
}

/// Outcome of encrypting a standalone file into `<name>.paranoic`.
class AndroidEncryptedFileResult {
  const AndroidEncryptedFileResult({required this.outputPath, required this.originalDeleted, required this.bytes});
  final String outputPath;
  final bool originalDeleted;
  final int bytes;
}

/// Metadata and handle (`f:<id>`) of an opened standalone `.paranoic` file in memory.
class AndroidOpenedFile {
  const AndroidOpenedFile({required this.handle, required this.name, required this.size, required this.modifiedMs});
  final String handle;
  final String name;
  final int size;
  final int modifiedMs;
}

/// Outcome of full master-key rotation (Re-key).
class AndroidRotatedVault {
  const AndroidRotatedVault({this.cleanupId, this.recoveryKey, required this.deviceBound});
  final String? cleanupId;
  final String? recoveryKey;
  final bool deviceBound;
}
