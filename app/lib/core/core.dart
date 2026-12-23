import 'package:paranoic/design/l10n.dart';


/// One row of a folder listing.
class FileEntry {
  const FileEntry(this.id, this.name, this.detail, {this.folder = false, this.bytes, this.modifiedMs});
  /// Real size and change time, when the entry comes from the core.
  final int? bytes;
  final int? modifiedMs;
  final String id;
  final String name;
  /// The second line: item count and size for folders, size and kind for files.
  final String detail;
  final bool folder;
  String get extension => name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';
}

/// Real installed applications & APK share of storage: vibrant emerald green.
const appsShareColor = 0xFF34D399;

/// OS / System & residual partition usage: clean slate-steel tone, distinct from Apps.
const systemShareColor = 0xFF64748B;

/// One slice of storage usage. [id]: photo, video, audio, documents, archives, other, apps or system.
class UsageShare {
  const UsageShare(this.id, this.gb, this.color);
  final String id;
  String get title => switch (id) {
        'photo' => t.categoryPhoto,
        'video' => t.categoryVideo,
        'audio' => t.categoryAudio,
        'documents' => t.categoryDocuments,
        'archives' => t.categoryArchives,
        'apps' => t.usageApps,
        'system' => t.usageSystem,
        'systemAndAppData' => t.usageSystemAndAppData,
        _ => t.usageOtherFiles,
      };
  final double gb;
  final int color; // ARGB
}

class StorageUsage {
  const StorageUsage(this.usedGb, this.totalGb);
  final double usedGb;
  final double totalGb;
  double get fraction => usedGb / totalGb;
}

/// The label that marks a favourite. It is stored with the owner's files, so it never changes with the
/// interface language; screens show [AppLocalizations.labelFavorites] for it.
const favoritesLabel = 'Избранное';

/// The folder inside the app's own place where internal encrypted folders live (matches `vaults.rs::HOME`).
const vaultsFolder = 'Хранилища';

/// Names Android gives the drives (StorageAccess.kt); they are stored as place names, so they stay as they are
/// and [volumeTitle] translates them for the screen.
const internalMemoryName = 'Внутренняя память';
const _removableName = 'Съёмный носитель';
const _driveName = 'Накопитель';

String volumeTitle(String name) => switch (name) {
      internalMemoryName => t.placeInternal,
      _removableName => t.placeRemovable,
      _driveName => t.placeDrive,
      _ => name,
    };


/// One tile of the Home categories. [id]: photo, video, audio, documents, archives, downloads or vaults.
class CategoryCount {
  const CategoryCount(this.id, this.icon, this.count, this.tone);
  final String id;
  String get title => switch (id) {
        'photo' => t.categoryPhoto,
        'video' => t.categoryVideo,
        'audio' => t.categoryAudio,
        'documents' => t.categoryDocuments,
        'archives' => t.categoryArchives,
        'vaults' => t.categoryVaults,
        _ => t.categoryDownloads,
      };
  final String icon;
  final int? count;
  final int tone; // 0 text, 1 green, 2 blue, 3 sand
}

/// The Home tile that leads to the encrypted folders. It never tells how many there are, only whether some are open.
const vaultsTile = CategoryCount('vaults', 'vaultfolder', null, 1);

/// A place as the screens show it. [id] identifies it; [title] is only for showing and follows the language.
class Place {
  const Place(this.id, this.title, this.icon, this.value, {this.detail});
  final String id;
  final String title;
  final String icon;
  final String? value;
  final String? detail;
}

/// A real text file open in the editor: [save] writes over it only if unchanged since opening
/// (otherwise it throws `FileChanged`); [saveCopy] writes a new file beside it and returns its name.
class TextSource {
  const TextSource(this.text, this.save, this.saveCopy);
  final String text;
  final Future<void> Function(String text) save;
  final Future<String> Function(String text) saveCopy;
}
