import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:paranoic/bridge/api/vaults.dart' as vaults;
import 'package:paranoic/bridge/api/app.dart' as app;
import 'package:paranoic/bridge/api/attention.dart' as attn;
import 'package:paranoic/bridge/api/cloud.dart' as cloud;
import 'package:paranoic/bridge/api/documents.dart' as docs;
import 'package:paranoic/bridge/api/events.dart' as ev;
import 'package:paranoic/bridge/api/files.dart' as files;
import 'package:paranoic/bridge/api/lock.dart' as lock;
import 'package:paranoic/bridge/api/media.dart' as media;
import 'package:paranoic/bridge/api/model.dart' as m;
import 'package:paranoic/bridge/api/scanner.dart' as scan;
import 'package:paranoic/bridge/api/settings.dart' as stored;
import 'package:paranoic/bridge/api/transfer.dart' as handover;
import 'package:paranoic/bridge/api/trash.dart' as tr;
import 'package:paranoic/bridge/frb_generated.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/media_server.dart';
import 'package:paranoic/platform/device.dart';

/// Where the app's native libraries are installed: the document worker and PDFium live there.
Future<String> _libDir() => Device.current.nativeLibraryDir();

/// Why the core did not start on a platform that has it (an error code), shown instead of the app; null otherwise.
String? coreFailure;

/// Loads the Rust library and starts the core in the app's private folders. `null` when it cannot start; then
/// [coreFailure] says why, and the app shows that instead of pretending with sample data.
Future<CoreServices?> startNative() async {
  final folder = getApplicationSupportDirectory()..ignore();
  final libraries = _libDir()..ignore();
  try {
    await RustLib.init();
  } catch (_) {
    coreFailure = 'library';
    return null;
  }
  try {
    final base = await folder;
    final state = Directory('${base.path}${Platform.pathSeparator}state');
    final own = Directory('${base.path}${Platform.pathSeparator}Paranoic');
    await app.start(stateRoot: state.path, workspaceRoot: own.path, libDir: await libraries);
    return _Native();
  } on m.CoreError catch (e) {
    coreFailure = e.name;
    return null;
  } catch (_) {
    coreFailure = 'unknown';
    return null;
  }
}

class _Native implements CoreServices {
  @override
  Future<String> diagnosticsReportText() => app.diagnosticsReportText();

  @override
  Future<List<(int, String, int, int, String)>> selfCheck({bool network = false}) async =>
      [for (final c in await docs.selfCheck(network: network)) (c.group, c.id, c.status, c.count.toInt(), c.subject)];

  @override
  Future<DocumentCatalog> documentCatalog() async {
    final catalog = await docs.documentCatalog();
    return DocumentCatalog([for (final entry in catalog.entries) (entry.at.placeId, _entryInfo(entry))], partial: catalog.partial);
  }

  @override
  Future<List<PlaceInfo>> places() async => [for (final p in await files.places()) _place(p)];

  @override
  Future<PlaceInfo> attachFolder(String path) async => _place(await files.attachFolder(path: path));

  @override
  Future<PlaceInfo> attachFolderNamed(String path, String name) async => _place(await files.attachFolderNamed(path: path, name: name));

  @override
  Future<PlaceInfo> attachSafFolder(String treeUri, String label) async => _place(await files.attachSafFolder(treeUri: treeUri, label: label));

  @override
  Future<String?> placeSafUri(String placeId) async {
    try {
      return await files.placeSafUri(placeId: placeId);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> refreshPlaces() => files.refreshPlaces();

  @override
  Future<List<EntryInfo>> list(String placeId, String path) async {
    final listing = await files.list(at: m.Spot(placeId: placeId, path: path));
    return [
      for (final e in listing.entries)
        EntryInfo(e.at.path, e.name, folder: e.kind == m.EntryKind.folder, bytes: e.bytes.toInt(), modifiedMs: e.modifiedMs?.toInt(), link: e.kind == m.EntryKind.link),
    ];
  }

  @override
  Future<List<EntryInfo>> search(String placeId, String query, {int limit = 200}) async => [
        for (final e in await files.search(placeId: placeId, query: query, limit: limit))
          EntryInfo(e.at.path, e.name, folder: e.kind == m.EntryKind.folder, bytes: e.bytes.toInt(), modifiedMs: e.modifiedMs?.toInt(), link: e.kind == m.EntryKind.link),
      ];

  static scan.ScanPage _page(Uint8List photo, List<(double, double)> corners, int rotation, int filter, [String ocrText = '']) =>
      scan.ScanPage(
        bytes: photo,
        corners: Float32List.fromList([for (final (x, y) in corners) ...[x, y]]),
        rotation: rotation,
        filter: filter,
        ocrText: ocrText,
      );

  @override
  Future<List<(double, double)>> scanDetect(Uint8List photo) async {
    final c = await scan.scanDetect(photo: photo);
    return [for (var i = 0; i + 1 < c.length; i += 2) (c[i].toDouble(), c[i + 1].toDouble())];
  }

  @override
  Future<Uint8List> scanPreview(Uint8List photo, List<(double, double)> corners, int rotation, int filter) =>
      scan.scanPreview(pageIn: _page(photo, corners, rotation, filter));

  @override
  Future<void> scanSave(String placeId, String parent, String name, List<(Uint8List, List<(double, double)>, int, int, String)> pages) =>
      scan.scanSave(
        parent: m.Spot(placeId: placeId, path: parent),
        name: name,
        pages: [for (final (b, c, r, f, ocr) in pages) _page(b, c, r, f, ocr)],
      );

  @override
  Future<List<AttentionInfo>> attention() async => [
        for (final a in await attn.attention())
          AttentionInfo(_job(a.job), reason: a.reason, canRestore: a.canRestore, canDiscard: a.canDiscard, canFinish: a.canFinish, canAccept: a.canAccept),
      ];

  @override
  Future<void> attentionReviewed(String id) => attn.attentionReviewed(id: id);
  @override
  Future<void> attentionRestore(String id) => attn.attentionRestore(id: id);
  @override
  Future<void> attentionFinish(String id) => attn.attentionFinish(id: id);
  @override
  Future<void> attentionDiscard(String id) => attn.attentionDiscard(id: id);
  @override
  Future<void> attentionAccept(String id) => attn.attentionAccept(id: id);

  @override
  Future<List<String>> fileLabels(String placeId, String path) => files.fileLabels(at: m.Spot(placeId: placeId, path: path));

  @override
  Future<void> setFileLabels(String placeId, String path, List<String> labels) =>
      files.setFileLabels(at: m.Spot(placeId: placeId, path: path), labels: labels);

  @override
  Future<List<(String, EntryInfo)>> labelledFiles(String label) async => [
        for (final e in await files.labelledFiles(label: label))
          (e.at.placeId, EntryInfo(e.at.path, e.name, folder: e.kind == m.EntryKind.folder, bytes: e.bytes.toInt(), modifiedMs: e.modifiedMs?.toInt(), link: e.kind == m.EntryKind.link)),
      ];


  @override
  Future<List<(String, int, int, int)>> mediaIndex() async {
    return await Device.current.mediaLibrary?.index() ?? const [];
  }

  @override
  Future<String?> placeRoot(String placeId) async {
    try {
      return await files.localPath(at: m.Spot(placeId: placeId, path: ''));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> videoFrame(String placeId, String path, int side) async {
    final library = Device.current.mediaLibrary;
    if (library == null) return null;
    return library.videoFrame(await files.localPath(at: m.Spot(placeId: placeId, path: path)), side);
  }

  @override
  Future<bool> openWith(String placeId, String path) async {
    return Device.current.openWith(await files.localPath(at: m.Spot(placeId: placeId, path: path)));
  }

  @override
  Future<bool> shareFiles(List<(String placeId, String path)> chosen) async => Device.current.shareFiles([
        for (final (place, path) in chosen) await files.localPath(at: m.Spot(placeId: place, path: path)),
      ]);

  @override
  Future<ServerCertInfo> probeServerCert(String url) async {
    final c = await cloud.probeServerCert(url: url);
    return ServerCertInfo(
      host: c.host,
      port: c.port,
      sha256Hex: c.sha256Hex,
      sha256Colon: c.sha256Colon,
      trustedByCa: c.trustedByCa,
    );
  }


  @override
  Future<PlaceInfo> attachWebdavWithOptions(
    String url,
    String user,
    Uint8List secret, {
    required bool rememberPassword,
    String? certSha256,
  }) async {
    try {
      return _place(await cloud.attachWebdavWithOptions(
        url: url,
        user: user,
        secret: secret,
        rememberPassword: rememberPassword,
        certSha256: certSha256,
      ));
    } on m.CoreError catch (e) {
      if (e == m.CoreError.certMismatch) throw const CertMismatch();
      if (e == m.CoreError.denied || e == m.CoreError.wrongPassword) throw const PasswordNeeded();
      if (e == m.CoreError.cancelled) throw const WorkStopped();
      rethrow;
    }
  }

  @override
  Future<List<SavedServerInfo>> savedServers() async => [
        for (final s in await cloud.savedServers())
          SavedServerInfo(
            id: s.id,
            label: s.label,
            url: s.url,
            user: s.user,
            connected: s.connected,
            rememberPassword: s.rememberPassword,
            pinnedCert: s.pinnedCert,
          ),
      ];

  @override
  Future<PlaceInfo> connectServer(String placeId, {Uint8List? secret}) async {
    try {
      return _place(await cloud.connectServer(placeId: placeId, secret: secret));
    } on m.CoreError catch (e) {
      if (e == m.CoreError.certMismatch) throw const CertMismatch();
      if (e == m.CoreError.denied || e == m.CoreError.wrongPassword || e == m.CoreError.passwordRequired) {
        throw const PasswordNeeded();
      }
      rethrow;
    }
  }

  @override
  Future<void> disconnectServer(String placeId) => cloud.disconnectServer(placeId: placeId);

  @override
  Future<List<PlaceInfo>> servers() async => [for (final p in await cloud.servers()) _place(p)];


  @override
  Future<void> forgetPlace(String placeId) async {
    final safUri = await placeSafUri(placeId);
    await cloud.forgetPlace(placeId: placeId);
    if (safUri != null && safUri.isNotEmpty) {
      await Device.current.storageAccess?.releaseSafFolder(safUri);
    }
  }

  /// This device's addresses in the local network, ordered so Wi-Fi / hotspot LAN comes first
  /// and cellular / dummy interfaces never bloat the QR code or delay connection by 3 s per dead IP.
  static Future<List<String>> _hosts() async {
    final raw = <(String, String)>[];
    for (final i in await NetworkInterface.list(includeLoopback: false, type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLinkLocal) raw.add((i.name, a.address));
      }
    }
    return prioritizeLanHosts(raw);
  }

  static List<m.Spot> _spots(List<(String, String)> files) => [for (final (p, path) in files) m.Spot(placeId: p, path: path)];

  @override
  Future<(String, String, int, List<bool>)> transferOffer({required bool send, required List<(String, String)> files, (String, String)? target}) async {
    final o = await handover.transferOffer(send: send, hosts: await _hosts(), files: _spots(files),
        target: target == null ? null : m.Spot(placeId: target.$1, path: target.$2));
    return (o.id, o.payload, o.size, o.modules);
  }

  @override
  Future<bool> transferCode(String payload) => handover.transferCode(payload: payload);

  @override
  Future<String> transferJoin(String payload, {required List<(String, String)> files, (String, String)? target}) =>
      handover.transferJoin(payload: payload, files: _spots(files), target: target == null ? null : m.Spot(placeId: target.$1, path: target.$2));

  static TransferOutcome _transferOutcome(handover.TransferOutcome o) => switch (o) {
        handover.TransferOutcome.inProgress => TransferOutcome.inProgress,
        handover.TransferOutcome.completed => TransferOutcome.completed,
        handover.TransferOutcome.partial => TransferOutcome.partial,
        handover.TransferOutcome.cancelled => TransferOutcome.cancelled,
        handover.TransferOutcome.failed => TransferOutcome.failed,
      };

  @override
  Future<TransferInfo> transferStatus(String id) async {
    final s = await handover.transferStatus(id: id);
    final warn = s.pendingWarning;
    return TransferInfo(
      phase: s.phase,
      outcome: _transferOutcome(s.outcome),
      filesDone: s.filesDone,
      filesTotal: s.filesTotal,
      bytesDone: s.bytesDone.toInt(),
      bytesTotal: s.bytesTotal.toInt(),
      current: s.current,
      stored: s.stored,
      error: s.error,
      manifestDigest: s.manifestDigest,
      pendingWarning: warn == null
          ? null
          : TransferFileWarning(fileName: warn.fileName, verdict: warn.verdict, issues: warn.issues),
    );
  }

  @override
  Future<TransferManifestPage> transferManifestPage(String id, {int offset = 0, int limit = 50}) async {
    final p = await handover.transferManifestPage(id: id, offset: offset, limit: limit);
    return TransferManifestPage(
      items: [for (final i in p.items) TransferManifestItem(name: i.name, size: i.size.toInt())],
      total: p.total,
      offset: p.offset,
      digest: p.digest,
    );
  }

  @override
  Future<void> transferAccept(String id, {String manifestDigest = ''}) =>
      handover.transferAccept(id: id, manifestDigest: manifestDigest);

  @override
  Future<void> transferDecideWarning(String id, {required bool allow}) =>
      handover.transferDecideWarning(id: id, allow: allow);

  @override
  Future<void> transferCancel(String id) => handover.transferCancel(id: id);

  @override
  Future<String?> qrDecode(Uint8List gray, int width, int height) => handover.qrDecode(gray: gray, width: width, height: height);

  @override
  Future<String?> qrDecodeKey(Uint8List gray, int width, int height) => handover.qrDecodeKey(gray: gray, width: width, height: height);

  @override
  Future<PlaceOverview> overview(String placeId) async {
    final o = await media.overview(placeId: placeId);
    return PlaceOverview(total: o.totalBytes.toInt(), free: o.freeBytes.toInt(), downloads: o.downloads.toInt(), partial: o.partial,
        kindBytes: [for (final b in o.kindBytes) b.toInt()], kindCounts: [for (final c in o.kindCounts) c.toInt()],
        week: [for (final w in o.week) w], folders: [for (final f in o.folders) (f.path, f.bytes.toInt())]);
  }

  @override
  Future<List<EntryInfo>> mediaScan(String placeId, {int limit = 100000}) async => [
        for (final e in await media.mediaScan(placeId: placeId, limit: limit))
          EntryInfo(e.at.path, e.name, folder: false, bytes: e.bytes.toInt(), modifiedMs: e.modifiedMs?.toInt()),
      ];

  @override
  Future<MediaSource> openMedia(String placeId, String path) async {
    // A plain file on this device goes to the player by its path: it seeks and starts at once. Only what has
    // no path here (a server, an encrypted vault) is read through the core.
    try {
      final local = await files.localPath(at: m.Spot(placeId: placeId, path: path));
      if (await File(local).exists()) return MediaSource(Uri.file(local), () async {});
    } catch (_) {}
    return MediaServer.instance.serve(await media.streamOpen(at: m.Spot(placeId: placeId, path: path)), path);
  }

  @override
  Future<(int, Uint8List)> readHead(String placeId, String path, int len) async {
    final s = await media.streamOpen(at: m.Spot(placeId: placeId, path: path));
    try {
      final size = s.size.toInt();
      return (size, await media.streamRead(id: s.id, offset: BigInt.zero, len: len < size ? len : size));
    } finally {
      await media.streamClose(id: s.id).catchError((_) {});
    }
  }


  @override
  Future<JobInfo> createFolder(String placeId, String parent, String name) async =>
      _job(await files.createFolder(parent: m.Spot(placeId: placeId, path: parent), name: name, requestId: files.newRequestId()));

  @override
  Future<JobInfo> delete(String placeId, String path, {bool recursive = false}) async =>
      _job(await files.delete(at: m.Spot(placeId: placeId, path: path), recursive: recursive, requestId: files.newRequestId()));

  @override
  Future<JobInfo> rename(String placeId, String path, String newName) async =>
      _job(await files.rename(at: m.Spot(placeId: placeId, path: path), newName: newName, requestId: files.newRequestId()));

  @override
  Future<JobInfo> transfer(String placeId, String path, String toPlace, String parent, String name, {required bool move}) async {
    try {
      return _job(await files.transfer(source: m.Spot(placeId: placeId, path: path), parent: m.Spot(placeId: toPlace, path: parent), name: name,
          mode: move ? m.TransferMode.move : m.TransferMode.copy, conflict: move ? m.Conflict.refuse : m.Conflict.keepBoth,
          requestId: files.newRequestId()));
    } on m.CoreError catch (e) {
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<(String, String)> inspect(String placeId, String path) async {
    final info = await files.inspect(at: m.Spot(placeId: placeId, path: path));
    return (info.kind.name, info.mime);
  }

  @override
  Future<IncomingFileVerdict> inspectIncomingFile(String stagedPath, String rawName) async {
    final r = await files.inspectIncomingFile(stagedPath: stagedPath, rawName: rawName);
    return IncomingFileVerdict(
      safeName: r.safeName,
      bytes: r.bytes.toInt(),
      detectedKind: r.detectedKind,
      detectedMime: r.detectedMime,
      verdict: r.verdict,
      issues: List<String>.unmodifiable(r.issues),
    );
  }

  @override
  Future<String> importIncomingFile(String stagedPath, String placeId, String parentPath, String rawName) async {
    try {
      // The core answers with the name it found free; callers work with the path.
      final name = await files.importIncomingFile(stagedPath: stagedPath, parent: m.Spot(placeId: placeId, path: parentPath), rawName: rawName);
      return parentPath.isEmpty ? name : '$parentPath/$name';
    } on m.CoreError catch (e) {
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<String> fileHash(String placeId, String path) => files.fileHash(at: m.Spot(placeId: placeId, path: path));

  @override
  Future<(String, String)> textOpen(String placeId, String path) async {
    final t = await docs.textOpen(at: m.Spot(placeId: placeId, path: path));
    return (t.text, t.version);
  }

  @override
  Future<String> textSave(String placeId, String path, String version, String text) async {
    try {
      return await docs.textSave(at: m.Spot(placeId: placeId, path: path), version: version, text: text);
    } on m.CoreError catch (e) {
      if (e == m.CoreError.changed) throw const FileChanged();
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<Uint8List> imagePng(String placeId, String path, int side) => docs.imagePng(at: m.Spot(placeId: placeId, path: path), side: side);

  @override
  Future<(int, Uint8List)> pdfPage(String placeId, String path, int page, int width) async {
    final p = await docs.pdfPage(at: m.Spot(placeId: placeId, path: path), page: page, width: width);
    return (p.pages, p.png);
  }

  @override
  Future<(List<int>, int?)> pdfSearch(String placeId, String path, String query, int start) async {
    final r = await docs.pdfSearch(at: m.Spot(placeId: placeId, path: path), query: query, start: start);
    return (r.pages.toList(), r.nextPage);
  }

  @override
  Future<void> pdfClose() => docs.pdfClose();

  static Future<T> _password<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on m.CoreError catch (e) {
      if (e == m.CoreError.passwordRequired || e == m.CoreError.wrongPassword) throw const PasswordNeeded();
      if (e == m.CoreError.cancelled) throw const WorkStopped();
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<List<ArchiveEntryInfo>> archiveList(String placeId, String path, Uint8List password) => _password(() async => [
        for (final e in await docs.archiveList(at: m.Spot(placeId: placeId, path: path), password: password))
          ArchiveEntryInfo(e.path, folder: e.folder, size: e.size.toInt(), encrypted: e.encrypted, weak: e.weak),
      ]);

  @override
  Future<void> stopLongWork() => docs.stopLongWork();

  @override
  Future<void> archiveCreate(String placeId, String parent, String name, List<String> sources, Uint8List password) async {
    try {
      await docs.archiveCreate(sources: [for (final path in sources) m.Spot(placeId: placeId, path: path)],
          password: password, parent: m.Spot(placeId: placeId, path: parent), name: name);
    } on m.CoreError catch (error) {
      if (error == m.CoreError.conflict) throw const FileNameTaken();
      if (error == m.CoreError.weakPassword) throw const FormatException('weak password');
      if (error == m.CoreError.cancelled) throw const WorkStopped();
      if (error == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<void> archiveExtract(String placeId, String path, Uint8List password, String parent, String name, {List<String>? entries, String? targetPlaceId}) => _password(() {
        final encoded = entries != null && entries.isNotEmpty ? '$name\n${entries.join('\n')}' : name;
        return docs.archiveExtract(at: m.Spot(placeId: placeId, path: path), password: password,
            targetParent: m.Spot(placeId: targetPlaceId ?? placeId, path: parent), name: encoded);
      });

  @override
  Future<(String, String)?> officeTextOpen(String placeId, String path) async {
    final t = await docs.officeTextOpen(at: m.Spot(placeId: placeId, path: path));
    return t == null ? null : (t.text, t.version);
  }
  @override
  Future<String> officeTextSave(String placeId, String path, String version, String text) async {
    try {
      return await docs.officeTextSave(at: m.Spot(placeId: placeId, path: path), version: version, text: text);
    } on m.CoreError catch (e) {
      if (e == m.CoreError.changed) throw const FileChanged();
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }
  @override
  Future<String> officeTextSaveAs(String placeId, String parent, String name, String text) async {
    try {
      return await docs.officeTextSaveAs(parent: m.Spot(placeId: placeId, path: parent), name: name, text: text);
    } on m.CoreError catch (error) {
      if (error == m.CoreError.conflict) throw const FileNameTaken();
      if (error == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }
  @override
  Future<OfficeDoc> officeOpen(String placeId, String path) async {
    final v = await docs.officeOpen(at: m.Spot(placeId: placeId, path: path));
    return OfficeDoc(workbook: v.kind == 2, truncated: v.truncated,
        blocks: [
          for (final b in v.blocks)
            DocBlock(b.kind, heading: b.heading, list: b.list, rows: b.rows, image: b.image, description: b.description,
                runs: [for (final r in b.runs) (text: r.text, bold: r.bold, italic: r.italic, underline: r.underline)]),
        ],
        sheets: [for (final sh in v.sheets) (name: sh.name, rows: sh.rows)]);
  }

  @override
  Future<DocMetadataInfo> documentMetadataRead(String placeId, String path) async {
    final r = await docs.documentMetadataRead(at: m.Spot(placeId: placeId, path: path));
    return DocMetadataInfo(
      format: r.format,
      author: r.author,
      title: r.title,
      description: r.description,
      date: r.date,
      place: r.place,
      software: r.software,
      hasExtra: r.hasExtra,
      hasCommentsOrRevisions: r.hasCommentsOrRevisions,
      hasAttachments: r.hasAttachments,
      hasSignatures: r.hasSignatures,
      hasIncrementalRevisions: r.hasIncrementalRevisions,
    );
  }

  @override
  Future<String> documentMetadataStrip(String placeId, String path, {bool extended = false}) async {
    try {
      return await docs.documentMetadataStrip(at: m.Spot(placeId: placeId, path: path), extended: extended);
    } on m.CoreError catch (e) {
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<String> documentMetadataWrite(
    String placeId,
    String path, {
    required String author,
    required String description,
    required String date,
    required String place,
    bool extended = false,
  }) async {
    try {
      return await docs.documentMetadataWrite(
        at: m.Spot(placeId: placeId, path: path),
        author: author,
        description: description,
        date: date,
        place: place,
        extended: extended,
      );
    } on m.CoreError catch (e) {
      if (e == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<String> textSaveAs(String placeId, String parent, String name, String text) async {
    try {
      return await docs.textSaveAs(parent: m.Spot(placeId: placeId, path: parent), name: name, text: text);
    } on m.CoreError catch (error) {
      if (error == m.CoreError.conflict) throw const FileNameTaken();
      if (error == m.CoreError.noSpace) throw const NoSpaceError();
      rethrow;
    }
  }

  @override
  Future<CleanupReport> cleanupScan(String placeId, {bool deep = false}) async {
    final report = await files.cleanupScanMode(placeId: placeId, deep: deep);
    return CleanupReport(
      [for (final group in report.duplicates) [for (final file in group) _entryInfo(file)]],
      [for (final file in report.largeFiles) _entryInfo(file)],
      partial: report.partial,
      duplicateHashes: report.duplicateHashes,
      deep: report.deep,
      scannedFiles: report.scannedFiles.toInt(),
      reclaimableBytes: report.reclaimableBytes.toInt(),
    );
  }

  @override
  Future<VerifiedDuplicateDeleteInfo> cleanupDeleteVerifiedDuplicates(
    List<DuplicateDeleteCandidateInfo> candidates, {
    required bool permanent,
  }) async {
    final res = await files.cleanupDeleteVerifiedDuplicates(
      candidates: [
        for (final c in candidates)
          files.DuplicateCandidate(
            target: m.Spot(placeId: c.placeId, path: c.targetPath),
            keeper: m.Spot(placeId: c.placeId, path: c.keeperPath),
            expectedSize: BigInt.from(c.expectedSize),
            expectedHash: c.expectedHash,
            hashKind: c.hashKind,
          ),
      ],
      permanent: permanent,
    );
    return VerifiedDuplicateDeleteInfo(
      trashedPaths: [for (final s in res.trashed) s.path],
      deletedPermanentlyPaths: [for (final s in res.deletedPermanently) s.path],
      skippedChangedPaths: [for (final s in res.skippedChanged) s.path],
      failedPaths: [for (final s in res.failed) s.path],
      trashedBytes: res.trashedBytes.toInt(),
      freedBytes: res.freedBytes.toInt(),
    );
  }

  @override
  Future<List<(String, EntryInfo)>> recentFiles() async =>
      [for (final file in await files.recentFiles()) (file.at.placeId, _entryInfo(file))];

  @override
  Future<void> rememberFile(String placeId, String path) =>
      files.rememberFile(at: m.Spot(placeId: placeId, path: path));

  @override
  Future<void> clearRecentFiles() => files.clearRecentFiles();

  EntryInfo _entryInfo(m.Entry file) => EntryInfo(file.at.path, file.name, folder: file.kind == m.EntryKind.folder,
      bytes: file.bytes.toInt(), modifiedMs: file.modifiedMs?.toInt(), link: file.kind == m.EntryKind.link);

  static TrashSupportMode _trashSupportMode(tr.TrashSupport s) => switch (s) {
        tr.TrashSupport.supported => TrashSupportMode.supported,
        tr.TrashSupport.unsupported => TrashSupportMode.unsupported,
        tr.TrashSupport.unavailable => TrashSupportMode.unavailable,
      };

  static TrashCatalogStateInfo _trashCatalogState(tr.TrashCatalogState s) => switch (s) {
        tr.TrashCatalogState.ready => TrashCatalogStateInfo.ready,
        tr.TrashCatalogState.missing => TrashCatalogStateInfo.missing,
        tr.TrashCatalogState.locked => TrashCatalogStateInfo.locked,
        tr.TrashCatalogState.corrupt => TrashCatalogStateInfo.corrupt,
        tr.TrashCatalogState.recovering => TrashCatalogStateInfo.recovering,
      };

  static TrashEntryStateInfo _trashEntryState(tr.TrashEntryState s) => switch (s) {
        tr.TrashEntryState.moving => TrashEntryStateInfo.moving,
        tr.TrashEntryState.ready => TrashEntryStateInfo.ready,
        tr.TrashEntryState.restoring => TrashEntryStateInfo.restoring,
        tr.TrashEntryState.purging => TrashEntryStateInfo.purging,
        tr.TrashEntryState.needsAttention => TrashEntryStateInfo.needsAttention,
        tr.TrashEntryState.orphaned => TrashEntryStateInfo.orphaned,
      };

  static TrashItemInfo _trashItem(tr.TrashItem i) => TrashItemInfo(
        id: i.id,
        placeId: i.placeId,
        path: i.path,
        name: i.name,
        folder: i.folder,
        bytes: i.bytes.toInt(),
        approx: i.approx,
        sizePending: i.sizePending,
        deletedMs: i.deletedMs.toInt(),
        discoveredMs: i.discoveredMs.toInt(),
        detectedKind: i.detectedKind,
        state: _trashEntryState(i.state),
        available: i.available,
      );

  static TrashReportInfo _trashReport(tr.TrashReport r) => TrashReportInfo(
        items: [for (final s in r.items) (placeId: s.placeId, path: s.path)],
        succeededIds: List<String>.of(r.succeededIds),
        failed: [for (final f in r.failed) TrashFailureInfo(placeId: f.at.placeId, path: f.at.path, error: f.error.name)],
      );

  @override
  Future<TrashSupportMode> trashSupport(String placeId) async =>
      _trashSupportMode(await tr.trashSupport(placeId: placeId));


  @override
  Future<TrashStatsInfo> trashStats() async {
    final s = await tr.trashStats();
    return TrashStatsInfo(
      readyCount: s.readyCount,
      totalBytes: s.totalBytes.toInt(),
      unavailableCount: s.unavailableCount,
      pendingCount: s.pendingCount,
      orphanedCount: s.orphanedCount,
      catalogState: _trashCatalogState(s.catalogState),
      clockJumpPaused: s.clockJumpPaused,
    );
  }

  @override
  Future<TrashCatalogStateInfo> trashRetryOpen() async => _trashCatalogState(await tr.trashRetryOpen());

  @override
  Future<int> trashRecoverCorrupt() => tr.trashRecoverCorrupt();


  @override
  Future<TrashReportInfo> trashMove(List<({String place, String path, bool folder})> items) async =>
      _trashMove(items, unchecked: false);

  @override
  Future<TrashReportInfo> trashMoveUnchecked(List<({String place, String path, bool folder})> items) async =>
      _trashMove(items, unchecked: true);

  Future<TrashReportInfo> _trashMove(List<({String place, String path, bool folder})> items, {required bool unchecked}) async =>
      _trashReport(await tr.trashMove(unchecked: unchecked, items: [
        for (final i in items) tr.TrashTarget(at: m.Spot(placeId: i.place, path: i.path), folder: i.folder),
      ]));

  @override
  Future<({String? path, bool complete})> nestedVault(String placeId, String path) async {
    final found = await tr.nestedVault(at: m.Spot(placeId: placeId, path: path));
    return (path: found.path, complete: found.complete);
  }

  @override
  Future<bool> serverKeepsTrash(String placeId) => cloud.serverKeepsTrash(placeId: placeId);


  @override
  Future<List<TrashItemInfo>> trashListPage(int offset, int limit) async =>
      [for (final i in await tr.trashListPage(offset: offset, limit: limit)) _trashItem(i)];

  @override
  Future<TrashReportInfo> trashRestore(List<String> ids) async => _trashReport(await tr.trashRestore(ids: ids));

  @override
  Future<({String placeId, String path})> trashRestoreTo(
    String id,
    String targetPlaceId,
    String targetParent, {
    String? fileName,
  }) async {
    final spot = await tr.trashRestoreTo(
      id: id,
      targetParent: m.Spot(placeId: targetPlaceId, path: targetParent),
      fileName: fileName,
    );
    return (placeId: spot.placeId, path: spot.path);
  }

  @override
  Future<TrashReportInfo> trashPurge(List<String> ids) async => _trashReport(await tr.trashPurge(ids: ids));

  @override
  Future<TrashReportInfo> trashPurgeAllAvailable() async => _trashReport(await tr.trashPurgeAllAvailable());

  @override
  Future<int> trashPurgeExpired(int days) => tr.trashPurgeExpired(days: days);

  @override
  Future<int> trashConfirmClockPurge(int days) => tr.trashConfirmClockPurge(days: days);

  @override
  Future<int> trashRebindVolume(String placeId) => tr.trashRebindVolume(placeId: placeId);

  @override
  Future<int> trashCount() => tr.trashCount();

  @override
  Future<JobInfo> cancel(String jobId) async => _job(await files.cancel(id: jobId));

  @override
  Future<List<JobInfo>> jobs() async => [for (final j in await files.jobs()) _job(j)];

  @override
  Stream<List<JobInfo>?> events() =>
      ev.events().map((e) => e.jobs == null ? null : [for (final j in e.jobs!) _job(j)]);

  @override
  Future<Map<String, Object?>> settings() async => (jsonDecode(await stored.settings()) as Map).cast<String, Object?>();

  @override
  Future<void> setSetting(String key, Object? value) => stored.setSetting(key: key, jsonValue: jsonEncode(value));

  @override
  Future<void> lockAll() => vaults.lockAll();

  AppLockStatusInfo _mapAppLockStatus(lock.AppLockStatus s) => AppLockStatusInfo(
        state: switch (s.state) {
          lock.AppLockState.notConfigured => AppLockStateInfo.notConfigured,
          lock.AppLockState.locked => AppLockStateInfo.locked,
          lock.AppLockState.unlocked => AppLockStateInfo.unlocked,
          lock.AppLockState.deviceKeyUnavailable => AppLockStateInfo.deviceKeyUnavailable,
          lock.AppLockState.corrupt => AppLockStateInfo.corrupt,
        },
        set: s.set_,
        retryAfterMs: s.retryAfterMs.toInt(),
      );

  @override
  Future<AppLockStatusInfo> appLockStatus() async => _mapAppLockStatus(await lock.appLockStatus());

  @override
  Future<AppLockStatusInfo> appLockRetryOpen() async => _mapAppLockStatus(await lock.appLockRetryOpen());

  @override
  Future<void> appLockMarkBiometricUnlocked(String token) => lock.appLockMarkBiometricUnlocked(token: token);

  @override
  Future<void> appLockVerify(Uint8List password) => lock.appLockVerify(password: password);

  @override
  Future<void> appLockSet(Uint8List current, Uint8List fresh) => lock.appLockSet(current: current, new_: fresh);

  @override
  Future<void> appLockRemove(Uint8List current) => lock.appLockRemove(current: current);

  @override
  int get appLockMinLength => lock.appLockMinLength();

  @override
  Future<BackupSummary> createInternalBackup(
    String targetPlaceId,
    String targetPath,
    String fileName,
    Uint8List password,
  ) async {
    try {
      final r = await files.createInternalBackup(
        targetParent: m.Spot(placeId: targetPlaceId, path: targetPath),
        fileName: fileName,
        password: password,
      );
      return BackupSummary(
        outputName: r.outputName,
        filesCount: r.filesCount.toInt(),
        dirsCount: r.dirsCount.toInt(),
        bytes: r.bytes.toInt(),
      );
    } on m.CoreError catch (error) {
      if (error == m.CoreError.weakPassword) throw const FormatException('weak password');
      if (error == m.CoreError.cancelled) throw const WorkStopped();
      if (error == m.CoreError.noSpace) throw const NoSpaceError();
      if (error == m.CoreError.limit) throw const LimitError();
      rethrow;
    }
  }

  @override
  Future<RestoreSummary> restoreInternalBackup(
    String sourcePlaceId,
    String sourcePath,
    Uint8List password,
  ) =>
      _password(() async {
        try {
          final r = await files.restoreInternalBackup(
            source: m.Spot(placeId: sourcePlaceId, path: sourcePath),
            password: password,
          );
          return RestoreSummary(
            restoredFiles: r.restoredFiles.toInt(),
            restoredDirs: r.restoredDirs.toInt(),
            skippedExisting: r.skippedExisting.toInt(),
          );
        } on m.CoreError catch (error) {
          if (error == m.CoreError.invalid) throw const FormatException('invalid backup');
          if (error == m.CoreError.noSpace) throw const NoSpaceError();
          rethrow;
        }
      });

  static PlaceInfo _place(m.Place p) => PlaceInfo(p.id, p.name, writable: p.writable, removable: p.removable);

  static JobInfo _job(m.Job j) => JobInfo(j.id, j.kind.name, switch (j.phase) {
        m.JobPhase.queued => JobState.queued,
        m.JobPhase.running => JobState.running,
        m.JobPhase.done => JobState.done,
        m.JobPhase.failed => JobState.failed,
        m.JobPhase.cancelled => JobState.cancelled,
        m.JobPhase.needsAttention => JobState.attention,
      }, done: j.bytesDone.toInt(), total: j.bytesTotal?.toInt(), canCancel: j.canCancel, target: j.target?.path, error: j.error);
}

/// Orders candidate `(interfaceName, ipv4Address)` pairs for QR transfer offers so the peer
/// connects immediately over local Wi-Fi / hotspot instead of timing out on cellular or VPN IPs.
/// Keeps up to [maxHosts] deduplicated addresses so the QR matrix stays sparse and fast to scan.
List<String> prioritizeLanHosts(Iterable<(String, String)> candidates, {int maxHosts = 4}) {
  bool isPrivateLan(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    if (a == 192 && b == 168) return true;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    return false;
  }

  bool matchesAny(String name, List<String> prefixes) => prefixes.any(name.startsWith);

  // Never reachable from a peer on the same Wi-Fi/hotspot LAN.
  const dropPrefixes = ['rmnet', 'ccmni', 'pdp', 'seth', 'v4-rmnet', 'clat', 'dummy', 'lo', 'docker', 'veth', 'virbr', 'br-'];
  const wifiLanPrefixes = ['wlan', 'swlan', 'ap', 'softap', 'wifi', 'eth', 'en', 'wl', 'usb'];
  const vpnPrefixes = ['tun', 'tap', 'wg', 'tailscale', 'utun', 'ppp'];

  final tier0 = <String>[]; // Wi-Fi / hotspot / Ethernet private RFC1918
  final tier1 = <String>[]; // Other non-cellular, non-VPN private RFC1918
  final tier2 = <String>[]; // Non-cellular, non-VPN other IPv4
  final tierVpn = <String>[]; // VPN / mesh fallback when no local Wi-Fi exists

  final seen = <String>{};
  for (final (rawName, ip) in candidates) {
    if (!seen.add(ip)) continue;
    final name = rawName.toLowerCase();
    if (matchesAny(name, dropPrefixes)) continue;
    if (matchesAny(name, vpnPrefixes)) {
      tierVpn.add(ip);
      continue;
    }
    final priv = isPrivateLan(ip);
    if (matchesAny(name, wifiLanPrefixes) && priv) {
      tier0.add(ip);
    } else if (priv) {
      tier1.add(ip);
    } else {
      tier2.add(ip);
    }
  }

  final primary = [...tier0, ...tier1, ...tier2];
  final combined = primary.isNotEmpty ? [...primary, ...tierVpn] : tierVpn;
  return combined.take(maxHosts).toList();
}

