part of 'android_vaults.dart';

typedef CatalogVault = ({
  String name,
  String subtitle,
  String? placeId,
  String path,
  bool cryptomator,
  bool internal,
  bool pinned,
  bool available,
  String? serverId,
});

/// Every encrypted folder the app knows: its own, those at the top of connected places, and pinned ones.
Future<List<CatalogVault>> discoverVaults() async {
  final platform = Vaults();
  final core = LiveCore.active;
  final out = <CatalogVault>[];
  final seen = <String>{};

  // 1. App's own «Хранилища» folder with real format detection (Paranoic vs Cryptomator).
  final appPlace = core?.readablePlaces.where((p) => !p.removable).firstOrNull;
  if (appPlace != null) {
    try {
      await platform.listVaults(); // Ensures «Хранилища» exists.
      final found = await platform.probeVaults(appPlace.id, vaultsFolder);
      for (final v in found) {
        final key = '${v.placeId}\u0000${v.path}';
        if (!seen.add(key)) continue;
        final label = v.name.isNotEmpty ? v.name : v.path.split('/').last;
        out.add((
          name: label,
          subtitle: t.vaultFormatInsideApp(v.cryptomator ? 'Cryptomator' : 'Paranoic'),
          placeId: v.placeId,
          path: v.path,
          cryptomator: v.cryptomator,
          internal: true,
          pinned: false,
          available: true,
          serverId: null,
        ));
      }
    } catch (_) {}
  } else {
    final names = await platform.listVaults();
    for (final name in names) {
      out.add((
        name: name,
        subtitle: t.vaultParanoicInsideApp,
        placeId: null,
        path: '',
        cryptomator: false,
        internal: true,
        pinned: false,
        available: true,
        serverId: null,
      ));
    }
  }

  // 2. Top-level Paranoic & Cryptomator vaults in active external places (Internal Storage, SD, USB, SAF, connected WebDAV).
  final activeExternal = <CatalogVault>[];
  final activeExternalNames = <String>{};
  if (core != null) {
    for (final p in core.readablePlaces) {
      if (!p.removable) continue;
      try {
        final found = await platform.probeVaults(p.id, '');
        final placeLabel = core.titleOf(p);
        final isSaf = core.isSafPlace(p.id);
        for (final v in found) {
          final key = '${v.placeId}\u0000${v.path}';
          if (!seen.add(key)) continue;
          final label = v.name.isNotEmpty ? v.name : (v.path.isEmpty ? placeLabel : v.path.split('/').last);
          activeExternalNames.add(label.toLowerCase());
          final fmt = v.cryptomator ? 'Cryptomator' : 'Paranoic';
          activeExternal.add((
            name: label,
            subtitle: isSaf ? '$fmt · $placeLabel · ${t.placeReadOnly}' : '$fmt · $placeLabel',
            placeId: v.placeId,
            path: v.path,
            cryptomator: v.cryptomator,
            internal: false,
            pinned: PinnedVaults.contains(v.placeId, v.path),
            available: true,
            serverId: null,
          ));
        }
      } catch (_) {}
    }
  }

  // 3. Pinned external encrypted folders (saved across restarts, any depth on device/SD/USB/WebDAV).
  for (final pin in PinnedVaults.all()) {
    final key = '${pin.placeId}\u0000${pin.path}';
    if (!seen.add(key)) continue;
    final placeTitle = core?.placeTitleById(pin.placeId);
    final savedServer = core?.savedServers.where((s) => s.id == pin.placeId).firstOrNull;
    var available = false;
    var isCm = pin.cryptomator;
    if (core != null && placeTitle != null) {
      try {
        final entries = await core.services.list(pin.placeId, pin.path);
        final detected = LiveCore.vaultFormat([
          for (final e in entries) FileEntry(e.path, e.name, e.folder ? t.commonFolder : '', folder: e.folder),
        ]);
        if (detected != null) {
          isCm = detected;
          available = true;
        }
      } catch (_) {
        available = false;
      }
    }
    final parent = pin.path.contains('/') ? pin.path.substring(0, pin.path.lastIndexOf('/')) : '';
    final isDisconnectedServer = !available && placeTitle == null && savedServer != null;
    final isSafDetached = !available && placeTitle == null && savedServer == null && (core?.storageNeeded.value ?? false);
    // Avoid showing a stale detached duplicate when the same vault is already openable via a connected SAF folder.
    if (isSafDetached && activeExternalNames.contains(pin.name.toLowerCase())) {
      continue;
    }
    final isSaf = core != null && core.isSafPlace(pin.placeId);
    final fmt = isCm ? 'Cryptomator' : 'Paranoic';
    final where = placeTitle != null
        ? (parent.isEmpty ? placeTitle : '$placeTitle / $parent')
        : savedServer != null
            ? (parent.isEmpty ? savedServer.label : '${savedServer.label} / $parent')
            : t.vaultMediaDisconnected;
    out.add((
      name: pin.name,
      subtitle: available
          ? (isSaf ? '$fmt · $where · ${t.placeReadOnly}' : '$fmt · $where')
          : isDisconnectedServer
              ? '$fmt · $where · ${t.vaultServerConnectToOpen}'
              : isSafDetached
                  ? t.vaultUnavailableSaf(fmt)
                  : t.vaultUnavailableAt(fmt, where),
      placeId: pin.placeId,
      path: pin.path,
      cryptomator: isCm,
      internal: false,
      pinned: true,
      available: available,
      serverId: isDisconnectedServer ? savedServer.id : null,
    ));
  }

  out.addAll(activeExternal);
  if (core != null) core.vaultCount = out.length;
  _AndroidVaultCatalogState._cache = out;
  return out;
}

class AndroidVaultCatalog extends StatefulWidget {
  const AndroidVaultCatalog({super.key, required this.onNotice});
  final ValueChanged<String> onNotice;

  @override
  State<AndroidVaultCatalog> createState() => _AndroidVaultCatalogState();
}

class _AndroidVaultCatalogState extends State<AndroidVaultCatalog> {
  static List<CatalogVault>? _cache;
  late Future<List<CatalogVault>> _vaults = discoverVaults();

  @override
  void initState() {
    super.initState();
    vaultCatalogRefresh.addListener(_reload);
    LiveCore.active?.changes.addListener(_placesChanged);
  }

  String _places = _placeIds();
  static String _placeIds() => [for (final p in LiveCore.active?.readablePlaces ?? const <PlaceInfo>[]) p.id].join(' ');

  /// A drive or a server came or went: its encrypted folders do too.
  void _placesChanged() {
    final now = _placeIds();
    if (now == _places) return;
    _places = now;
    _reload();
  }

  @override
  void dispose() {
    vaultCatalogRefresh.removeListener(_reload);
    LiveCore.active?.changes.removeListener(_placesChanged);
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(() => _vaults = discoverVaults());
  }

  Future<void> _open(CatalogVault v) async {
    if (!v.available) {
      final core = LiveCore.active;
      final server = v.serverId == null ? null : core?.savedServers.where((s) => s.id == v.serverId).firstOrNull;
      if (core != null && server != null) {
        final connected = await connectSavedServer(context, core, server, widget.onNotice);
        if (!connected || !mounted) return;
        _reload();
      } else {
        widget.onNotice(t.vaultCurrentlyUnavailable);
        return;
      }
    }
    if (!mounted) return;
    await openAndroidVault(
      context,
      widget.onNotice,
      name: v.name,
      placeId: v.placeId,
      path: v.path,
      cryptomator: v.cryptomator,
    );
    _reload();
  }

  bool _deleting = false;

  Future<void> _deleteVault(CatalogVault v) async {
    if (_deleting) return;
    final core = LiveCore.active;
    final placeId = v.placeId;
    if (core == null || placeId == null || v.path.isEmpty) {
      widget.onNotice(t.vaultPathResolveFailed);
      return;
    }
    _deleting = true;
    try {
      final deleted = await deleteItems(context, core, [(place: placeId, path: v.path, folder: true)],
          warning: t.vaultDeletePermanentWarning);
      if (!deleted) return;
      unawaited(Device.current.vaultBiometrics?.disable(canonicalVaultBioKey(placeId: placeId, root: v.path, name: v.name)));
      if (v.pinned) PinnedVaults.unpin(placeId, v.path);
      _cache = _cache?.where((item) => !(item.placeId == placeId && item.path == v.path)).toList();
      Haptics.success();
      widget.onNotice(t.vaultDeletedNotice(v.name));
    } catch (e, st) {
      notifyError(
        layer: 'vault',
        code: 'VAULT_DELETE_FAIL',
        summary: t.vaultDeleteFailedNotice(v.name),
        diagSummary: t.vaultDeleteFailedDiag,
        error: e,
        stack: st,
      );
    } finally {
      _deleting = false;
      vaultCatalogRefresh.value++;
    }
  }

  void _vaultMenu(CatalogVault v) {
    final core = LiveCore.active;
    final placeTitle = v.placeId == null ? null : core?.placeTitleById(v.placeId!);
    final parentPath = v.path.contains('/') ? v.path.substring(0, v.path.lastIndexOf('/')) : '';
    showGlassSheet<void>(
      context,
      title: v.name,
      subtitle: v.subtitle,
      body: (sheet) => GlassList(children: [
        if (v.available)
          GlassRow(
            icon: 'lock',
            title: t.vaultOpenAction,
            tint: v.cryptomator ? Palette.blue : Palette.green,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_open(v));
            },
          ),
        if (v.available && placeTitle != null)
          GlassRow(
            icon: 'folder',
            title: t.vaultShowInFiles,
            subtitle: parentPath.isEmpty ? placeTitle : '$placeTitle / $parentPath',
            onTap: () {
              Navigator.of(sheet).pop();
              showInFiles(context, v.placeId!, parentPath);
            },
          ),
        if (!v.internal && v.placeId != null)
          v.pinned
              ? GlassRow(
                  icon: 'x',
                  title: t.vaultUnpinTitle,
                  subtitle: t.vaultUnpinSub,
                  tint: Palette.sand,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    PinnedVaults.unpin(v.placeId!, v.path);
                    Haptics.tap();
                    widget.onNotice(t.vaultUnpinnedNotice(v.name));
                  },
                )
              : GlassRow(
                  icon: 'pin',
                  title: t.vaultPinTitle,
                  subtitle: t.vaultPinSub,
                  tint: Palette.blue,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    PinnedVaults.pin(placeId: v.placeId!, path: v.path, name: v.name, cryptomator: v.cryptomator);
                    Haptics.success();
                    widget.onNotice(t.workspacePinnedValue(v.name));
                  },
                ),
        if (v.available && v.placeId != null && v.path.isNotEmpty)
          GlassRow(
            icon: 'trash',
            title: t.vaultDeleteTitle,
            subtitle: t.vaultDeleteSub,
            tint: Palette.red,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_deleteVault(v));
            },
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CatalogVault>>(
    future: _vaults,
    initialData: _cache,
    builder: (context, snapshot) {
      final items = snapshot.data ?? _cache ?? const <CatalogVault>[];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionTitle(t.protectionVaultsTitle, action: snapshot.hasData || _cache != null ? '${items.length}' : ''),
        if (items.isNotEmpty)
          GlassList(children: [
            for (final v in items)
              Opacity(
                opacity: v.available ? 1 : .55,
                child: GlassRow(
                  icon: 'vaultfolder',
                  title: v.name,
                  subtitle: v.subtitle,
                  tint: v.cryptomator ? Palette.blue : Palette.green,
                  onTap: () => _open(v),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (v.pinned) ...[
                      RefIcon('pin', size: 14, color: Palette.faint),
                      const SizedBox(width: 2),
                    ],
                    ToolButton(icon: 'more', size: 32, onTap: () => _vaultMenu(v)),
                  ]),
                ),
              ),
          ])
        else if (snapshot.hasData)
          Glass2(
            depth: 1,
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            child: Column(children: [
              IconDisc('vaultfolder', size: 46, color: Palette.faint),
              const SizedBox(height: 8),
              Text(t.vaultEmptyListTitle, style: ts(14, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(t.vaultEmptyListSub,
                  textAlign: TextAlign.center, style: ts(12, color: Palette.faint)),
            ]),
          )
        else if (snapshot.error case final PlatformException error)
          Text(androidSecureError(error), style: ts(12, color: Palette.sand)),
      ]);
    },
  );
}
