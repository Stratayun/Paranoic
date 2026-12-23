part of 'android_vaults.dart';

class _AndroidVaultScreen extends StatefulWidget {
  const _AndroidVaultScreen({
    required this.platform,
    required this.name,
    required this.token,
    required this.initialPath,
    required this.onNotice,
    required this.where,
    required this.recovery,
    required this.paranoic,
    required this.requiresKey,
    required this.deviceBound,
    required this.bioKey,
    this.confirmedHeaderHash,
    required this.sourcePlaceId,
    required this.sourcePath,
    this.readOnlySaf = false,
    this.incoming = const [],
  });
  final Vaults platform;
  /// Files chosen elsewhere, waiting for a folder of this vault.
  final List<(String placeId, String relPath)> incoming;
  /// Where the vault lives, for the subtitle.
  final String where;
  /// Cryptomator vaults and v2 key+password vaults do not use password-only recovery setup here.
  final bool recovery;
  /// True for Paranoic vaults (supports full master-key rotation / Re-key).
  final bool paranoic;
  final bool requiresKey;
  final bool deviceBound;
  final String bioKey;
  final String? confirmedHeaderHash;
  final String? sourcePlaceId;
  final String sourcePath;
  /// True when the vault lives on an Android SAF tree (atomic manifest replacement is unavailable;
  /// viewing and exporting stay enabled while write operations are hidden).
  final bool readOnlySaf;
  final ValueChanged<String> onNotice;
  final String name;
  final int token;
  final List<String> initialPath;

  @override
  State<_AndroidVaultScreen> createState() => _AndroidVaultScreenState();
}

class _AndroidVaultScreenState extends State<_AndroidVaultScreen> {
  final _folderName = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  late List<String> _path = widget.initialPath;
  late List<(String, String)> _incoming = widget.incoming;
  AndroidVaultListing? _listing;
  String? _error;
  String? _preview;
  AndroidVaultEntry? _selected;
  bool _locked = false;
  bool _busy = false;
  bool _creatingFolder = false;
  /// Names chosen in the open folder.
  final _marked = <String>{};
  final _query = TextEditingController();
  /// Names of the whole vault, read when a search starts and forgotten when it ends.
  List<_Found> _names = const [];
  bool _reading = false;
  bool _searchCut = false;
  int _unread = 0;
  int _searchRun = 0;
  static const _searchLimit = 20000, _searchShown = 200;
  bool _bioChecked = false;
  bool _bioEnrolled = false;
  ModalRoute<dynamic>? _route;
  final int _lockWatch = secretsLocked.value;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _onAppHidden);
    secretsLocked.addListener(_lockedElsewhere);
    _load(_path);
    unawaited(_checkBioState());
  }

  void _onAppHidden() {
    if (isHideLockSuppressed || !Prefs.get<bool>('security.lockOnHide')) return;
    _hide();
  }

  Future<void> _checkBioState() async {
    final bio = Device.current.vaultBiometrics;
    if (!widget.paranoic || bio == null || widget.bioKey.isEmpty) {
      if (mounted) setState(() => _bioChecked = true);
      return;
    }
    try {
      final has = await bio.hasEnrollment(widget.bioKey);
      if (mounted) {
        setState(() {
          _bioEnrolled = has;
          _bioChecked = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _bioChecked = true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    secretsLocked.removeListener(_lockedElsewhere);
    _lifecycle.dispose();
    _folderName.dispose();
    _query.dispose();
    super.dispose();
  }

  void _lockedElsewhere() {
    if (secretsLocked.value == _lockWatch || !mounted) return;
    _close();
  }

  Future<void> _load(List<String> destination) => _run(() async {
    final listing = await widget.platform.listVaultEntries(widget.token, destination);
    if (mounted && !_locked) {
      setState(() {
        if (!listEquals(_path, destination)) _marked.clear();
        _path = destination;
        _listing = listing;
      });
      _keepMarks();
    }
  });

  void _keepMarks() {
    final present = {for (final e in _listing?.entries ?? const <AndroidVaultEntry>[]) e.name};
    if (_marked.any((name) => !present.contains(name))) setState(() => _marked.retainAll(present));
  }

  List<AndroidVaultEntry> get _shown => sortVaultEntries(_listing?.entries ?? const [], Prefs.get<String>('vault.sort'));
  List<AndroidVaultEntry> get _chosen => [for (final e in _shown) if (_marked.contains(e.name)) e];

  void _mark(AndroidVaultEntry entry) {
    if (_busy || _locked) return;
    Haptics.tap();
    setState(() { if (!_marked.remove(entry.name)) _marked.add(entry.name); });
  }

  void _endSearch() {
    _searchRun++;
    _query.clear();
    if (!mounted) return;
    setState(() { _names = const []; _reading = false; _searchCut = false; _unread = 0; });
  }

  /// The first letter reads the names of every folder once, shallow folders first; later letters only filter them.
  Future<void> _searchChanged(String text) async {
    if (text.trim().isEmpty) return _endSearch();
    setState(() {});
    if (_reading || _names.isNotEmpty || _locked) return;
    final run = ++_searchRun;
    bool alive() => mounted && !_locked && run == _searchRun;
    setState(() => _reading = true);
    final names = <_Found>[];
    final folders = <List<String>>[const []];
    var unread = 0, cut = false;
    for (var i = 0; i < folders.length && !cut; i++) {
      final path = folders[i];
      try {
        final listing = await widget.platform.listVaultEntries(widget.token, path);
        if (!alive()) return;
        for (final entry in sortVaultEntries(listing.entries, 'name')) {
          if (names.length >= _searchLimit) { cut = true; break; }
          names.add((path: path, entry: entry));
          if (entry.folder) folders.add([...path, entry.name]);
        }
        if (i % 25 == 0) setState(() => _names = List.of(names));
      } on PlatformException catch (error) {
        if (!alive() || error.code == 'locked') return;
        unread++;
      }
    }
    if (alive()) setState(() { _names = names; _reading = false; _searchCut = cut; _unread = unread; });
  }

  List<_Found> get _found {
    final q = _query.text.trim().toLowerCase();
    return q.isEmpty ? const [] : [for (final f in _names) if (f.entry.name.toLowerCase().contains(q)) f];
  }

  /// A result opens where it lies: its folder is shown, and a file opens at once.
  Future<void> _openFound(_Found found) async {
    if (_busy || _locked) return;
    _endSearch();
    FocusManager.instance.primaryFocus?.unfocus();
    await _load(found.entry.folder ? [...found.path, found.entry.name] : found.path);
    if (!found.entry.folder && _error == null && mounted && !_locked) await _view(found.entry);
  }

  /// Runs [action] over [entries] one by one; what failed stays, and the reason is said.
  Future<void> _each(List<AndroidVaultEntry> entries, Future<void> Function(AndroidVaultEntry entry) action, String Function(int done) said) => _run(() async {
    final path = _path;
    var done = 0;
    PlatformException? failed;
    for (final entry in entries) {
      try {
        await action(entry);
        done++;
      } on PlatformException catch (error) {
        failed ??= error;
        if (error.code == 'locked' || error.code == 'no_space') break;
      }
      if (!mounted || _locked) return;
    }
    final listing = await widget.platform.listVaultEntries(widget.token, path);
    if (!mounted || _locked) return;
    setState(() {
      _listing = listing;
      if (failed != null) _error = t.vaultDonePartly(done, entries.length, androidSecureError(failed));
      if (failed == null) _marked.clear();
    });
    _keepMarks();
    if (failed == null) {
      Haptics.success();
      widget.onNotice(said(done));
    }
  });

  Future<void> _move(List<AndroidVaultEntry> entries) async {
    if (_busy || _locked || entries.isEmpty) return;
    final from = List<String>.of(_path);
    final target = await showGlassSheet<List<String>>(
      context,
      title: t.vaultMoveTitle,
      subtitle: entries.length == 1 ? entries.single.name : t.filesItemsCount(entries.length),
      body: (sheet) => _VaultFolderChooser(
        root: widget.name,
        from: from,
        moving: {for (final e in entries) if (e.folder) e.name},
        list: (path) => widget.platform.listVaultEntries(widget.token, path),
        onPick: (path) => Navigator.of(sheet).pop(path),
      ),
    );
    if (target == null || !mounted || _locked) return;
    await _each(entries, (e) => widget.platform.moveVaultEntry(widget.token, from, e, target), t.vaultMovedCount);
  }

  Future<void> _deleteMarked() async {
    final entries = _chosen;
    if (_busy || _locked || entries.isEmpty) return;
    final path = List<String>.of(_path);
    final confirmed = await confirmDeletion(context, [for (final e in entries) e.name], warning: t.vaultDeleteManyWarning);
    if (!confirmed || !mounted || _locked) return;
    await _each(entries, (e) => widget.platform.deleteVaultEntry(widget.token, path, e), t.vaultDeletedCount);
  }

  /// Readable copies of the chosen files, all into one folder.
  Future<void> _exportMarked() async {
    final entries = _chosen;
    final core = LiveCore.active;
    if (_busy || _locked || entries.isEmpty || core == null) return;
    if (entries.where((e) => e.lengthUnconfirmed).firstOrNull case final odd?) {
      if (!await _confirmLengthUnconfirmed(odd, exporting: true)) return;
    }
    if (!mounted || _locked) return;
    final path = List<String>.of(_path);
    final picked = await pickFolder(context, core, title: t.vaultSaveCopy, action: t.commonSave);
    if (picked == null || !mounted || _locked) return;
    await _each(entries, (e) => widget.platform.exportVaultFileToSpot(widget.token, path, e.name, picked.$1, picked.$2), t.vaultExportedCount);
    core.invalidateListings();
    unawaited(core.refreshHome());
  }

  /// Pictures straight into this folder: encrypted from memory, never in the gallery.
  Future<void> _takePhotos() async {
    if (_busy || _locked) return;
    final path = List<String>.of(_path);
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => CameraShot(
      hint: t.vaultPhotoHint(widget.name),
      preset: ResolutionPreset.max,
      onShot: (photo) => _keepPhoto(path, photo),
    )));
    if (mounted && !_locked) await _load(path);
  }

  Future<String?> _keepPhoto(List<String> path, Uint8List photo) async {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stem = 'IMG_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}_${now.millisecond.toString().padLeft(3, '0')}';
    try {
      await widget.platform.addVaultBytes(widget.token, path, '$stem.jpg', photo);
      Haptics.success();
      return null;
    } on PlatformException catch (error) {
      return androidSecureError(error);
    } finally {
      photo.fillRange(0, photo.length, 0);
    }
  }

  /// The system back goes one step up before it closes the vault.
  bool get _canLeave => _locked || (_marked.isEmpty && _query.text.isEmpty && _selected == null && _path.isEmpty);

  void _stepBack() {
    if (_marked.isNotEmpty) {
      setState(_marked.clear);
    } else if (_query.text.isNotEmpty) {
      _endSearch();
    } else if (_selected != null) {
      setState(() { _preview = null; _selected = null; });
    } else if (_path.isNotEmpty) {
      unawaited(_load(_path.sublist(0, _path.length - 1)));
    }
  }

  Future<void> _delete(AndroidVaultEntry entry) async {
    final path = _path;
    final confirmed = await confirmDeletion(context, [entry.name],
        warning: entry.folder
            ? t.vaultDeleteFolderWarning
            : t.vaultDeleteFileWarning);
    if (!confirmed || !mounted || _locked || _busy) return;
    await _run(() async {
      await widget.platform.deleteVaultEntry(widget.token, path, entry);
      final listing = await widget.platform.listVaultEntries(widget.token, path);
      if (mounted && !_locked) setState(() => _listing = listing);
    });
  }

  Future<void> _rename(AndroidVaultEntry entry) async {
    final path = _path;
    final next = await showGlassSheet<String>(
      context,
      title: t.fileRename,
      subtitle: entry.name,
      avoidKeyboard: true,
      body: (sheet) => _RenameEntryForm(
        initial: entry.name,
        onSubmit: (value) => Navigator.of(sheet).pop(value),
      ),
    );
    if (next == null || next.isEmpty || next == entry.name || !mounted || _locked || _busy) return;
    await _run(() async {
      await widget.platform.renameVaultEntry(widget.token, path, entry, next);
      final listing = await widget.platform.listVaultEntries(widget.token, path);
      if (mounted && !_locked) {
        setState(() => _listing = listing);
        Haptics.success();
        widget.onNotice(t.filesRenamed(next));
      }
    });
  }

  Future<bool> _confirmLengthUnconfirmed(AndroidVaultEntry entry, {required bool exporting}) async {
    if (!entry.lengthUnconfirmed) return true;
    final proceed = await showGlassSheet<bool>(
      context,
      title: t.vaultLengthUnconfirmedTitle,
      subtitle: entry.name,
      body: (sheet) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(
          depth: 1,
          radius: 16,
          tint: Palette.sand.withValues(alpha: .10),
          padding: const EdgeInsets.all(12),
          child: Text(t.vaultLengthUnconfirmedBody, style: ts(12.5, color: Palette.ink)),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: GhostButton(label: t.commonCancel, onTap: () => Navigator.of(sheet).pop(false))),
          const SizedBox(width: 8),
          Expanded(
            child: AccentButton(
              label: exporting ? t.vaultLengthUnconfirmedExportAction : t.vaultLengthUnconfirmedOpenAction,
              onTap: () => Navigator.of(sheet).pop(true),
            ),
          ),
        ]),
      ]),
    );
    return proceed == true && mounted && !_locked;
  }

  void _entryMenu(AndroidVaultEntry entry) {
    if (_busy || _locked) return;
    final sub = entry.folder
        ? t.commonFolder
        : entry.lengthUnconfirmed
            ? '${LiveCore.size(entry.size)} · ${t.vaultLengthUnconfirmedShort}'
            : LiveCore.size(entry.size);
    showGlassSheet<void>(
      context,
      title: entry.name,
      subtitle: sub,
      body: (sheet) => GlassList(children: [
        GlassRow(
          icon: entry.folder ? 'folder' : 'eye',
          title: t.fileOpen,
          onTap: () {
            Navigator.of(sheet).pop();
            if (entry.folder) {
              unawaited(_load([..._path, entry.name]));
            } else {
              unawaited(_view(entry));
            }
          },
        ),
        if (!entry.folder) ...[
          GlassRow(
            icon: 'documentCat',
            title: t.vaultSaveUnencryptedCopy,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_exportUnencrypted(entry));
            },
          ),
          GlassRow(
            icon: 'lock',
            tint: Palette.accent,
            title: t.vaultExportEncryptedAction,
            subtitle: t.vaultExportEncryptedSub,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_exportEncrypted(entry));
            },
          ),
        ],
        GlassRow(
          icon: 'check',
          title: t.fileSelect,
          onTap: () {
            Navigator.of(sheet).pop();
            _mark(entry);
          },
        ),
        if (!widget.readOnlySaf) ...[
          GlassRow(
            icon: 'move',
            title: t.fileMove,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_move([entry]));
            },
          ),
          GlassRow(
            icon: 'edit',
            title: t.fileRename,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_rename(entry));
            },
          ),
          GlassRow(
            icon: 'trash',
            title: t.commonDelete,
            tint: Palette.red,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_delete(entry));
            },
          ),
        ],
      ]),
    );
  }

  Future<void> _mkdir() => _run(() async {
    final name = _folderName.text.trim();
    if (name.isEmpty) return;
    await widget.platform.makeVaultFolder(widget.token, _path, name);
    final listing = await widget.platform.listVaultEntries(widget.token, _path);
    if (mounted && !_locked) {
      _folderName.clear();
      setState(() {
        _creatingFolder = false;
        _listing = listing;
      });
    }
  });

  /// Photos, PDF, Office, video and audio open in the same viewers as ordinary files, decrypted in memory only.
  bool _openInViewer(AndroidVaultEntry entry) {
    final ext = entry.name.contains('.') ? entry.name.substring(entry.name.lastIndexOf('.') + 1).toLowerCase() : '';
    final file = widget.platform.vaultFile(widget.token, _path, entry.name);
    if (photoExtensions.contains(ext)) {
      final photos = [for (final e in _listing?.entries ?? const <AndroidVaultEntry>[]) if (!e.folder && photoExtensions.contains(
          e.name.contains('.') ? e.name.substring(e.name.lastIndexOf('.') + 1).toLowerCase() : '')) e];
      Navigator.of(context).push(PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) => LivePhotoViewer(
          files: [for (final p in photos) widget.platform.vaultFile(widget.token, _path, p.name)],
          start: photos.indexWhere((p) => p.name == entry.name).clamp(0, photos.length - 1)),
          transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child)));
      return true;
    }
    if (ext == 'pdf') { pushTool(context, LivePdfViewer(file: file)); return true; }
    if (officeExtensions.contains(ext)) { pushTool(context, LiveOfficeViewer(file: file)); return true; }
    if (ext == 'zip' || ext == '7z') {
      pushTool(context, MemoryZipViewer(name: entry.name, load: () => widget.platform.listVaultZip(widget.token, _path, entry.name)));
      return true;
    }
    if (videoExtensions.contains(ext)) {
      pushTool(context, LiveMediaPlayer(name: entry.name, video: true, open: file.openMedia, bytes: entry.size, protected: true));
      return true;
    }
    if (audioExtensions.contains(ext)) {
      openLiveAudio(context, name: entry.name, open: file.openMedia, bytes: entry.size, protected: true);
      return true;
    }
    return false;
  }

  /// Picks files in-app (same glass picker as Safe, with search) and encrypts them straight into
  /// this open vault without locking it or re-asking the password.
  Future<void> _addFiles() async {
    if (_busy || _locked || widget.readOnlySaf) return;
    final core = LiveCore.active;
    if (core == null) {
      _transfer();
      return;
    }
    final picked = await pickPlaceFiles(
      context,
      core,
      title: t.vaultAddToNamed(widget.name),
      action: t.vaultEncryptToFolder,
    );
    if (picked == null || picked.isEmpty) return;
    await _encryptHere(picked);
  }

  Future<void> _encryptHere(List<(String, String)> picked) async {
    if (!mounted || _busy || _locked) return;
    await _run(() async {
      await addFilesToVault(widget.platform, token: widget.token, name: widget.name, path: _path, sources: picked);
      if (!mounted || _locked) return;
      final listing = await widget.platform.listVaultEntries(widget.token, _path);
      if (mounted && !_locked) setState(() => _listing = listing);
    });
  }

  Future<void> _view(AndroidVaultEntry entry) async {
    if (_busy || _locked) return;
    if (!await _confirmLengthUnconfirmed(entry, exporting: false)) return;
    if (!mounted || _locked) return;
    if (!widget.readOnlySaf && secureTextSupported(entry.name) && entry.size <= 16 * 1024 * 1024) {
      await _editTextInVault(entry);
      return;
    }
    await _run(() async {
      if (_openInViewer(entry)) return;
      setState(() => _selected = entry);
      if (!secureTextSupported(entry.name) || entry.size > 2 * 1024 * 1024) return;
      final bytes = await widget.platform.previewVaultFile(widget.token, _path, entry.name);
      if (mounted && !_locked && identical(_selected, entry)) {
        setState(() => _preview = decodeSecureText(bytes));
      } else {
        bytes.fillRange(0, bytes.length, 0);
      }
    });
  }

  /// Opens a text/Markdown file directly inside the open vault in [TextEditor] (in memory only,
  /// zero plaintext outside the vault, Quick Lock wipes & closes immediately).
  Future<void> _editTextInVault(AndroidVaultEntry entry) async {
    final path = List<String>.of(_path);
    ({String text, String version})? opened;
    await _run(() async {
      opened = await widget.platform.openVaultText(widget.token, path, entry.name);
    });
    final doc = opened;
    if (doc == null || !mounted || _locked) return;

    var version = doc.version;
    var mutated = false;
    Future<String> saveCopyInVault(String content) async {
      var candidate = _separateCopyName(entry.name);
      for (var attempt = 0; attempt < 20; attempt++) {
        final raw = Uint8List.fromList(utf8.encode(content));
        try {
          await widget.platform.addVaultBytes(widget.token, path, candidate, raw);
          mutated = true;
          return candidate;
        } on PlatformException catch (e) {
          if (e.code != 'already_exists') rethrow;
          final dot = entry.name.lastIndexOf('.');
          final n = attempt + 2;
          candidate = dot > 0 && dot < entry.name.length - 1
              ? '${entry.name.substring(0, dot)}_copy_$n${entry.name.substring(dot)}'
              : '${entry.name}_copy_$n.txt';
        }
      }
      throw PlatformException(code: 'already_exists');
    }

    final source = TextSource(
      doc.text,
      (content) async {
        // For Cryptomator files whose trailing length could not be confirmed,
        // prompt to save a separate copy inside the vault instead of overwriting in-place.
        if (entry.lengthUnconfirmed) throw const FileChanged();
        version = await widget.platform.saveVaultText(widget.token, path, entry.name, version, content);
        mutated = true;
      },
      saveCopyInVault,
    );

    final isMarkdown = entry.name.toLowerCase().endsWith('.md') || entry.name.toLowerCase().endsWith('.markdown');
    await Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      pageBuilder: (_, _, _) => TextEditor(
        name: entry.name,
        source: source,
        previewInitially: isMarkdown,
        protected: true,
        onNotice: widget.onNotice,
      ),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));

    if (mutated && mounted && !_locked) {
      await _load(path);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || _locked) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on PlatformException catch (error) {
      if (mounted && !_locked) setState(() => _error = androidSecureError(error));
    } finally {
      if (mounted && !_locked) setState(() => _busy = false);
    }
  }

  void _hide() {
    _folderName.clear();
    _query.clear();
    _searchRun++;
    evictProtectedImages();
    final route = _route;
    if (route != null && mounted) Navigator.of(context).popUntil((r) => r == route || r.isFirst);
    if (!mounted) return;
    setState(() {
      _locked = true;
      _marked.clear();
      _names = const [];
      _reading = false;
      _listing = null;
      _path = const [];
      _preview = null;
      _selected = null;
      _error = null;
    });
  }

  void _close() {
    if (_locked && !mounted) return;
    _hide();
    if (mounted && (_route?.isActive ?? true)) {
      Navigator.of(context).pop();
    }
  }

  /// Password, master-key rotation (Re-key), per-vault fingerprint, and recovery key of the open vault.
  void _keys() {
    if (_busy || _locked) return;
    final bio = widget.paranoic ? Device.current.vaultBiometrics : null;
    final bioFuture = bio == null ? Future<bool>.value(false) : bio.hasEnrollment(widget.bioKey);
    showGlassSheet<void>(
      context,
      title: t.vaultKeysNamed(widget.name),
      subtitle: t.vaultKeysSub,
      body: (sheet) => FutureBuilder<bool>(
        future: bioFuture,
        builder: (context, snap) {
          final bioOn = snap.data == true;
          return GlassList(children: [
            if (!widget.readOnlySaf)
              GlassRow(
                icon: 'edit',
                title: t.vaultChangePassword,
                subtitle: widget.paranoic ? t.vaultChangePasswordSub : t.vaultCurrentPasswordNeeded,
                onTap: () {
                  Navigator.of(sheet).pop();
                  _changePassword();
                },
              ),
            if (bio != null)
              GlassRow(
                icon: 'fingerprint',
                tint: bioOn ? Palette.green : Palette.faint,
                title: t.vaultBioRowTitle,
                subtitle: bioOn ? t.vaultBioRowOn : t.vaultBioRowOff,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(_toggleVaultBiometrics(bio, currentlyOn: bioOn));
                },
              ),
            if (widget.paranoic && !widget.readOnlySaf)
              GlassRow(
                icon: 'lock',
                tint: Palette.accent,
                title: t.vaultRekeyTitle,
                subtitle: t.vaultRekeySub,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(_rekeyVault());
                },
              ),
            if (widget.recovery && !widget.readOnlySaf)
              GlassRow(icon: 'key', title: t.vaultNewRecoveryKey, subtitle: t.vaultOldRecoveryKeyInvalidated, onTap: () {
                Navigator.of(sheet).pop();
                _newRecovery();
              }),
          ]);
        },
      ),
    );
  }

  Future<void> _toggleVaultBiometrics(VaultBiometricUnlock bio, {required bool currentlyOn}) async {
    if (_busy || _locked || !widget.paranoic) return;
    if (currentlyOn) {
      await bio.disable(widget.bioKey);
      if (mounted) widget.onNotice(t.vaultBioDisabledNotice);
      return;
    }
    final status = await Device.current.fingerprint?.status();
    if (!mounted || _locked) return;
    if (status != null && status != FingerprintStatus.available) {
      widget.onNotice(t.secErrBiometricsUnavailable);
      return;
    }
    final passCtrl = TextEditingController();
    final keyCtrl = TextEditingController();
    var busy = false;
    var keyValid = !widget.requiresKey;
    var shown = false;
    String? err;
    try {
      await showGlassSheet<void>(
        context,
        title: t.vaultBioEnableTitle,
        subtitle: widget.name,
        avoidKeyboard: true,
        body: (sheet) => StatefulBuilder(
          builder: (context, setModal) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Glass2(
              depth: 1,
              radius: 14,
              padding: const EdgeInsets.all(12),
              child: Text(t.vaultBioEnableWarn, style: ts(12, color: Palette.sand, height: 1.45)),
            ),
            const SizedBox(height: 10),
            Text(t.vaultBioVerifyPass, style: ts(12, color: Palette.faint)),
            const SizedBox(height: 6),
            Glass2(
              depth: 1,
              radius: 14,
              padding: const EdgeInsets.only(left: 12, right: 6),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: passCtrl,
                    obscureText: !shown,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    style: ts(14.5),
                    cursorColor: Palette.accent,
                    decoration: InputDecoration(
                      hintText: t.vaultPasswordLabel,
                      hintStyle: ts(13.5, color: Palette.faint),
                      border: InputBorder.none,
                    ),
                  ),
                ),
                Pressable(
                  onTap: () => setModal(() => shown = !shown),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: PeekEye(open: shown, color: Palette.faint, size: 22),
                  ),
                ),
              ]),
            ),
            if (widget.requiresKey) ...[
              const SizedBox(height: 10),
              KeySourcePicker(
                controller: keyCtrl,
                enabled: !busy,
                hasValidKey: keyValid,
                onPickFile: () async {
                  final text = await pickKeyFileText();
                  if (text == null || !sheet.mounted) return;
                  final ok = text.isNotEmpty && await widget.platform.validateKey(text);
                  if (sheet.mounted) {
                    setModal(() {
                      if (ok) {
                        keyCtrl.text = text;
                        keyValid = true;
                        err = null;
                      } else {
                        keyValid = false;
                        err = t.keyCardInvalid;
                      }
                    });
                  }
                },
                onScanQr: LiveCore.active == null
                    ? null
                    : () async {
                        final code = await scanKeyQr(context, LiveCore.active!.services);
                        if (code == null || !sheet.mounted) return;
                        final ok = await widget.platform.validateKey(code);
                        if (sheet.mounted) {
                          setModal(() {
                            if (ok) {
                              keyCtrl.text = code;
                              keyValid = true;
                              err = null;
                            } else {
                              keyValid = false;
                              err = t.keyCardInvalid;
                            }
                          });
                        }
                      },
                onChanged: (v) async {
                  final trimmed = v.trim();
                  final ok = trimmed.isNotEmpty && await widget.platform.validateKey(trimmed);
                  if (sheet.mounted) setModal(() => keyValid = ok);
                },
              ),
            ],
            if (err case final msg?) ...[
              const SizedBox(height: 8),
              Text(msg, style: ts(12, color: Palette.red)),
            ],
            const SizedBox(height: 12),
            AccentButton(
              label: busy ? t.commonWorking : t.vaultBioEnableAction,
              icon: 'fingerprint',
              onTap: busy
                  ? () {}
                  : () async {
                      final password = passCtrl.text;
                      final keyText = widget.requiresKey ? keyCtrl.text.trim() : null;
                      if (password.isEmpty) return;
                      if (widget.requiresKey && !keyValid) {
                        setModal(() => err = t.keyCardRequired);
                        return;
                      }
                      setModal(() {
                        busy = true;
                        err = null;
                      });
                      String? bioToken;
                      try {
                        final effectivePlace = widget.sourcePlaceId ?? LiveCore.active?.appPlaceId;
                        final effectivePath = widget.sourcePlaceId == null ? '$vaultsFolder/${widget.name}' : widget.sourcePath;
                        if (effectivePlace == null) throw PlatformException(code: 'native_unavailable');
                        bioToken = await widget.platform.prepareVaultBioKek(
                          effectivePlace,
                          effectivePath,
                          password,
                          keyText: keyText,
                          headerHash: widget.confirmedHeaderHash,
                        );
                        final res = await bio.enable(
                          widget.bioKey,
                          bioToken,
                          title: t.vaultBioPromptEnable(widget.name),
                          negative: t.commonCancel,
                        );
                        if (!sheet.mounted) return;
                        if (res == 'ok') {
                          Haptics.success();
                          Navigator.of(sheet).pop();
                          widget.onNotice(t.vaultBioEnabledNotice);
                        } else if (res == 'cancelled') {
                          setModal(() => busy = false);
                        } else {
                          setModal(() {
                            busy = false;
                            err = t.secErrBiometricsUnavailable;
                          });
                        }
                      } on PlatformException catch (error) {
                        if (sheet.mounted) {
                          setModal(() {
                            busy = false;
                            err = androidSecureError(error);
                          });
                        }
                      } catch (_) {
                        if (sheet.mounted) {
                          setModal(() {
                            busy = false;
                            err = t.secErrBiometricsUnavailable;
                          });
                        }
                      } finally {
                        if (bioToken != null) unawaited(widget.platform.discardVaultBioToken(bioToken));
                      }
                    },
            ),
          ]),
        ),
      );
    } finally {
      passCtrl.clear();
      keyCtrl.clear();
      passCtrl.dispose();
      keyCtrl.dispose();
    }
  }

  Future<void> _rekeyVault() async {
    if (_busy || _locked) return;
    final deletedOld = await showRekeyVaultSheet(
      context,
      platform: widget.platform,
      token: widget.token,
      currentName: widget.name,
      sourcePlaceId: widget.sourcePlaceId,
      sourcePath: widget.sourcePath,
      sourceRequiresKey: widget.requiresKey,
      sourceDeviceBound: widget.deviceBound,
      onNotice: widget.onNotice,
    );
    if (deletedOld) {
      unawaited(Device.current.vaultBiometrics?.disable(widget.bioKey));
      if (mounted) _close();
    }
  }

  void _changePassword() => showGlassSheet<void>(context, title: t.vaultChangePassword, subtitle: widget.name, avoidKeyboard: true,
      body: (sheet) => _SecretForm(
        fields: [t.lockCurrentPassword, t.lockNewPassword, t.lockRepeatNewPassword],
        button: t.vaultChangePassword,
        generateNewIndices: const (1, 2),
        onGenerate: (passphrase) => widget.platform.generateSecret(passphrase: passphrase),
        onSubmit: (v) async {
          if (v[1] != v[2]) return t.vaultPasswordsDiffer;
          await widget.platform.changeVaultPassword(widget.token, v[0], v[1]);
          unawaited(Device.current.vaultBiometrics?.disable(widget.bioKey));
          if (sheet.mounted) Navigator.of(sheet).pop();
          widget.onNotice(t.vaultPasswordChanged);
          return null;
        },
      ));

  Future<void> _newRecovery() async {
    (String, String, List<int>)? draft;
    await showGlassSheet<void>(context, title: t.vaultNewRecoveryKey, subtitle: widget.name, avoidKeyboard: true,
        body: (sheet) => _SecretForm(
          fields: [t.vaultPasswordLabel],
          button: t.vaultGenerateKey,
          onSubmit: (v) async {
            draft = await widget.platform.prepareVaultRecovery(widget.token, v[0]);
            if (sheet.mounted) Navigator.of(sheet).pop();
            return null;
          },
        ));
    final d = draft;
    if (d == null || !mounted || _locked) return;
    final (id, text, ask) = d;
    var kept = false;
    await showGlassSheet<void>(context, title: t.vaultWriteDownKeyTitle, subtitle: t.vaultWriteDownKeySub, avoidKeyboard: true,
        body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Glass2(depth: 1, radius: 16, padding: const EdgeInsets.all(14),
              child: Text(text, textAlign: TextAlign.center, style: ts(16, weight: FontWeight.w600).copyWith(fontFamily: 'monospace', height: 1.6))),
          const SizedBox(height: 8),
          Text(t.vaultWriteDownKeyBody,
              style: ts(12, color: Palette.faint)),
          const SizedBox(height: 10),
          _SecretForm(
            fields: [for (final i in ask) t.vaultKeyGroup(i + 1)],
            secret: false,
            button: t.vaultSaveKey,
            onSubmit: (v) async {
              if (!await widget.platform.commitVaultRecovery(id, ask, v)) return t.vaultKeyGroupsMismatch;
              kept = true;
              if (sheet.mounted) Navigator.of(sheet).pop();
              widget.onNotice(t.vaultRecoveryKeySaved);
              return null;
            },
          ),
        ]));
    if (!kept) {
      try { await widget.platform.discardVaultRecovery(id); } on PlatformException catch (_) {}
    }
  }

  void _transfer({String? exportName}) {
    if (_busy || _locked) return;
    final request = (path: _path, exportName: exportName);
    _hide();
    Navigator.of(context).pop(request);
  }

  Future<void> _exportUnencrypted(AndroidVaultEntry entry) async {
    if (_busy || _locked) return;
    if (!await _confirmLengthUnconfirmed(entry, exporting: true)) return;
    if (!mounted || _locked) return;
    final core = LiveCore.active;
    if (core == null) {
      _transfer(exportName: entry.name);
      return;
    }
    final picked = await pickFolder(
      context,
      core,
      title: t.vaultSaveCopy,
      action: t.commonSave,
    );
    if (picked == null || !mounted || _locked) return;
    final (targetPlaceId, targetFolder) = picked;
    await _run(() async {
      await widget.platform.exportVaultFileToSpot(
        widget.token,
        List<String>.of(_path),
        entry.name,
        targetPlaceId,
        targetFolder,
      );
      core.invalidateListings();
      unawaited(core.refreshHome());
      Haptics.success();
      widget.onNotice(t.vaultFileExported);
    });
  }

  Future<void> _exportEncrypted(AndroidVaultEntry entry) async {
    if (_busy || _locked) return;
    if (!await _confirmLengthUnconfirmed(entry, exporting: true)) return;
    if (!mounted) return;
    final core = LiveCore.active;
    if (core == null) {
      widget.onNotice(t.vaultExportEncryptedFailed);
      return;
    }
    await exportVaultEntryEncrypted(
      context,
      platform: widget.platform,
      token: widget.token,
      vaultPath: _path,
      entryName: entry.name,
      core: core,
      onNotice: widget.onNotice,
    );
  }

  static String _separateCopyName(String original) {
    final dot = original.lastIndexOf('.');
    if (dot > 0 && dot < original.length - 1) {
      return '${original.substring(0, dot)}_copy${original.substring(dot)}';
    }
    return '${original}_copy.txt';
  }

  Future<void> _newDocument({String? initialName, String? initialBody, String? sheetTitle, String? sheetSub}) async {
    if (_busy || _locked) return;
    final path = List<String>.of(_path);
    final nameCtrl = TextEditingController(text: initialName ?? 'note.md');
    final bodyCtrl = TextEditingController(text: initialBody ?? '');
    ({String name, String body})? draft;
    try {
      draft = await showGlassSheet<({String name, String body})>(
        context,
        title: sheetTitle ?? t.vaultNewDocTitle,
        subtitle: sheetSub ?? t.vaultNewDocSub,
        avoidKeyboard: true,
        body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Glass2(
            depth: 1,
            radius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: nameCtrl,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              style: ts(14.5),
              cursorColor: Palette.accent,
              decoration: InputDecoration(
                hintText: t.vaultNewDocNameHint,
                hintStyle: ts(13.5, color: Palette.faint),
                border: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Glass2(
            depth: 1,
            radius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: TextField(
              controller: bodyCtrl,
              minLines: 4,
              maxLines: 8,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              style: ts(14),
              cursorColor: Palette.accent,
              decoration: InputDecoration(
                hintText: t.vaultNewDocBodyHint,
                hintStyle: ts(13.5, color: Palette.faint),
                border: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          AccentButton(
            label: t.vaultNewDocSave,
            icon: 'edit',
            onTap: () {
              var rawName = nameCtrl.text.trim();
              if (rawName.isEmpty) return;
              if (!rawName.contains('.')) rawName = '$rawName.md';
              Navigator.of(sheet).pop((name: rawName, body: bodyCtrl.text));
            },
          ),
        ]),
      );
    } finally {
      nameCtrl.clear();
      bodyCtrl.clear();
      nameCtrl.dispose();
      bodyCtrl.dispose();
    }
    if (draft == null || !mounted || _locked || _busy) return;
    final created = draft;
    await _run(() async {
      final bytes = Uint8List.fromList(utf8.encode(created.body));
      try {
        await widget.platform.addVaultBytes(widget.token, path, created.name, bytes);
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
      final listing = await widget.platform.listVaultEntries(widget.token, path);
      if (mounted && !_locked) {
        setState(() => _listing = listing);
        Haptics.success();
        widget.onNotice(t.vaultNewDocCreated(created.name));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final showBioTip = !_locked &&
        widget.paranoic &&
        _selected == null &&
        _path.isEmpty &&
        _bioChecked &&
        !_bioEnrolled &&
        Device.current.vaultBiometrics != null &&
        widget.bioKey.isNotEmpty &&
        !Prefs.get<bool>('security.vaultBioTipSeen');
    final hasKeyActions = !widget.readOnlySaf || (widget.paranoic && Device.current.vaultBiometrics != null);
    final searching = _query.text.trim().isNotEmpty;
    final shown = _shown;
    return PopScope(
      canPop: _canLeave,
      onPopInvokedWithResult: (popped, _) { if (!popped) _stepBack(); },
      child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ToolScaffold(
        title: _selected?.name ?? widget.name,
        subtitle: _locked ? t.vaultClosedNotice : _path.isEmpty ? widget.where : _path.join(' / '),
        actions: [
          if (!_locked && hasKeyActions) ToolButton(icon: 'key', onTap: _keys),
          ToolButton(icon: 'lock', onTap: _close),
        ],
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!_locked && widget.readOnlySaf) ...[
            Glass2(
              depth: 1,
              radius: 18,
              tint: Palette.sand.withValues(alpha: .10),
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                RefIcon('info', size: 17, color: Palette.sand),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.vaultSafReadOnlyTitle, style: ts(13, weight: FontWeight.w600, color: Palette.sand)),
                    const SizedBox(height: 3),
                    Text(t.vaultSafReadOnlyBody, style: ts(11.5, color: Palette.faint)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          if (!_locked && _incoming.isNotEmpty && _selected == null) ...[
            Row(children: [
              Expanded(
                child: Opacity(
                  opacity: _busy ? .45 : 1,
                  child: AccentButton(
                    label: t.vaultAddHere(_incoming.length),
                    icon: 'lock',
                    onTap: () {
                      if (_busy) return;
                      final chosen = _incoming;
                      setState(() => _incoming = const []);
                      unawaited(_encryptHere(chosen));
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ToolButton(icon: 'x', onTap: () => setState(() => _incoming = const [])),
            ]),
            const SizedBox(height: 10),
          ],
          if (showBioTip) ...[
            Glass2(
              depth: 1,
              radius: 18,
              tint: Palette.blue.withValues(alpha: .10),
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  RefIcon('biometric', size: 18, color: Palette.blue),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.vaultBioTipTitle, style: ts(13, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(t.vaultBioTipBody, style: ts(11.5, color: Palette.faint)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: AccentButton(
                      label: t.vaultBioTipSetup,
                      icon: 'biometric',
                      onTap: () {
                        Prefs.set('security.vaultBioTipSeen', true);
                        setState(() {});
                        final bio = Device.current.vaultBiometrics;
                        if (bio != null) {
                          unawaited(_toggleVaultBiometrics(bio, currentlyOn: false).then((_) => _checkBioState()));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GhostButton(
                      label: t.vaultBioTipDismiss,
                      onTap: () {
                        Prefs.set('security.vaultBioTipSeen', true);
                        setState(() {});
                      },
                    ),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          if (_locked)
            GhostButton(label: t.commonClose, icon: 'lock', onTap: _close)
          else if (_selected case final entry?) ...[
            GhostButton(label: t.vaultBackToFolder, icon: 'back', onTap: () => setState(() {
              _preview = null;
              _selected = null;
            })),
            const SizedBox(height: 10),
            if (entry.lengthUnconfirmed) ...[
              Glass2(
                depth: 1,
                radius: 16,
                tint: Palette.sand.withValues(alpha: .10),
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(t.vaultLengthUnconfirmedTitle, style: ts(12.5, weight: FontWeight.w700, color: Palette.sand)),
                  const SizedBox(height: 3),
                  Text(t.vaultLengthUnconfirmedBody, style: ts(11.5, color: Palette.faint)),
                ]),
              ),
              const SizedBox(height: 10),
            ],
            if (_preview case final text?) ...[
              Glass2(depth: 1, radius: 20, padding: const EdgeInsets.all(14), child: Text(text, style: ts(14))),
              if (!_busy && !widget.readOnlySaf && entry.lengthUnconfirmed) ...[
                const SizedBox(height: 10),
                GhostButton(
                  label: t.vaultLengthUnconfirmedSaveCopyAction,
                  icon: 'edit',
                  onTap: () => unawaited(_newDocument(
                    initialName: _separateCopyName(entry.name),
                    initialBody: text,
                    sheetTitle: t.vaultLengthUnconfirmedCopyTitle,
                    sheetSub: t.vaultLengthUnconfirmedCopySub,
                  )),
                ),
              ],
            ] else if (!_busy && _error == null)
              Text(t.vaultPreviewLimitNote, style: ts(12, color: Palette.faint)),
            if (!_busy) ...[
              const SizedBox(height: 10),
              GhostButton(label: t.vaultSaveUnencryptedCopy, icon: 'documentCat',
                onTap: () => unawaited(_exportUnencrypted(entry))),
              const SizedBox(height: 8),
              AccentButton(label: t.vaultExportEncryptedAction, icon: 'lock',
                onTap: () => unawaited(_exportEncrypted(entry))),
            ],
          ] else ...[
            if (_listing != null) ...[
              if (_marked.isNotEmpty)
                _VaultSelectionBar(
                  count: _marked.length,
                  all: _marked.length == shown.length,
                  onAll: () => setState(() => _marked.length == shown.length ? _marked.clear() : _marked.addAll([for (final e in shown) e.name])),
                  onClear: () => setState(_marked.clear),
                  onMove: widget.readOnlySaf ? null : () => unawaited(_move(_chosen)),
                  onExport: LiveCore.active == null || _chosen.any((e) => e.folder) ? null : () => unawaited(_exportMarked()),
                  onDelete: widget.readOnlySaf ? null : () => unawaited(_deleteMarked()),
                )
              else if (shown.isNotEmpty || _path.isNotEmpty || searching)
                Row(children: [
                  Expanded(child: Glass2(depth: 1, radius: 14, padding: const EdgeInsets.only(left: 12, right: 4), child: Row(children: [
                    RefIcon('search', size: 17, color: Palette.faint),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(
                      controller: _query,
                      autocorrect: false,
                      enableSuggestions: false,
                      enableIMEPersonalizedLearning: false,
                      onChanged: (text) => unawaited(_searchChanged(text)),
                      style: ts(14),
                      cursorColor: Palette.accent,
                      decoration: InputDecoration(hintText: t.vaultSearchHint, hintStyle: ts(13.5, color: Palette.faint), border: InputBorder.none),
                    )),
                    if (searching) ToolButton(icon: 'x', size: 32, onTap: _endSearch),
                  ]))),
                  const SizedBox(width: 6),
                  ToolButton(icon: 'sort', onTap: () => unawaited(_vaultSortMenu(context).then((_) { if (mounted) setState(() {}); }))),
                ]),
              const SizedBox(height: 10),
            ],
            if (searching) ..._results()
            else ...[
            if (_path.isNotEmpty)
              GhostButton(label: t.vaultUpLevel, icon: 'back', onTap: () => _load(_path.sublist(0, _path.length - 1))),
            if (_listing case final listing?) ...[
              if (listing.damaged > 0) Text(t.vaultDamagedEntries(listing.damaged), style: ts(12, color: Palette.sand)),
              if (listing.entries.isEmpty)
                Padding(padding: const EdgeInsets.all(12), child: Text(t.commonFolderEmpty, style: ts(13, color: Palette.faint)))
              else
                GlassList(children: [
                  for (final entry in shown)
                    GestureDetector(onLongPress: () => _mark(entry), child: GlassRow(
                      icon: entry.folder ? 'folder' : fileCategoryIconName(entry.name),
                      title: entry.name,
                      subtitle: entry.folder
                          ? t.commonFolder
                          : entry.lengthUnconfirmed
                              ? '${LiveCore.size(entry.size)} · ${t.vaultLengthUnconfirmedShort}'
                              : LiveCore.size(entry.size),
                      tint: entry.folder
                          ? Palette.accent
                          : entry.lengthUnconfirmed
                              ? Palette.sand
                              : null,
                      trailing: _marked.isNotEmpty
                          ? RoundCheck(on: _marked.contains(entry.name))
                          : _busy ? null : ToolButton(icon: 'more', size: 32, onTap: () => _entryMenu(entry)),
                      onTap: () => _marked.isNotEmpty ? _mark(entry) : entry.folder ? _load([..._path, entry.name]) : _view(entry),
                    )),
                ]),
              if (!_busy && !widget.readOnlySaf && _marked.isEmpty) ...[
                const SizedBox(height: 10),
                if (_creatingFolder) ...[
                  Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(
                    controller: _folderName, maxLength: 80, autocorrect: false, enableSuggestions: false, enableIMEPersonalizedLearning: false,
                    onSubmitted: (_) => _mkdir(),
                    decoration: InputDecoration(hintText: t.vaultFolderName, border: InputBorder.none),
                  )),
                  AccentButton(label: t.vaultCreateSubfolder, icon: 'folder', onTap: _mkdir),
                  GhostButton(label: t.commonCancel, icon: 'x', onTap: () {
                    _folderName.clear();
                    setState(() => _creatingFolder = false);
                  }),
                ] else ...[
                  Row(children: [
                    Expanded(child: GhostButton(label: t.vaultAddFile, icon: 'plus', onTap: _addFiles)),
                    const SizedBox(width: 8),
                    Expanded(child: GhostButton(label: t.vaultSubfolder, icon: 'folder',
                      onTap: () => setState(() => _creatingFolder = true))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: GhostButton(label: t.vaultNewDocAction, icon: 'edit', onTap: _newDocument)),
                    if (Device.current.hasCamera) ...[
                      const SizedBox(width: 8),
                      Expanded(child: GhostButton(label: t.vaultTakePhoto, icon: 'images', onTap: _takePhotos)),
                    ],
                  ]),
                ],
              ],
            ],
            ],
            if (_busy) const Center(child: CircularProgressIndicator()),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error, style: ts(12, color: Palette.sand)),
          ],
        ]),
      )),
    );
  }

  List<Widget> _results() {
    final found = _found;
    return [
      if (found.isEmpty && !_reading)
        Padding(padding: const EdgeInsets.all(12), child: Text(t.commonNothingFound, style: ts(13, color: Palette.faint)))
      else if (found.isNotEmpty)
        GlassList(children: [
          for (final f in found.take(_searchShown))
            GlassRow(
              icon: f.entry.folder ? 'folder' : fileCategoryIconName(f.entry.name),
              tint: f.entry.folder ? Palette.accent : null,
              title: f.entry.name,
              subtitle: [widget.name, ...f.path].join(' / '),
              onTap: () => unawaited(_openFound(f)),
            ),
        ]),
      if (_reading)
        const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
      else if (found.length > _searchShown || _searchCut)
        Padding(padding: const EdgeInsets.all(12), child: Text(t.vaultSearchNarrow, style: ts(12, color: Palette.faint))),
      if (_unread > 0)
        Padding(padding: const EdgeInsets.all(12), child: Text(t.vaultSearchUnread(_unread), style: ts(12, color: Palette.sand))),
    ];
  }
}
