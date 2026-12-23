import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/shell/navigation.dart' show showInFiles;

/// TOFU confirmation sheet for a self-signed or home-CA TLS certificate.
/// Returns true only if the owner explicitly trusts and pins [cert].
Future<bool> showCustomCertConfirmSheet(BuildContext context, ServerCertInfo cert) async {
  final trusted = await showGlassSheet<bool>(
    context,
    title: t.cloudCertCustomTitle,
    subtitle: t.cloudCertCustomSub,
    body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass2(
        depth: 1,
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.cloudCertCustomBody(cert.host, cert.port), style: ts(13, height: 1.45)),
          const SizedBox(height: 12),
          Text(t.cloudCertFingerprintLabel, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
          const SizedBox(height: 4),
          SelectableText(
            cert.sha256Colon,
            style: ts(12, weight: FontWeight.w600).copyWith(fontFamily: 'monospace', height: 1.4),
          ),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RefIcon('alert', size: 16, color: Palette.sand),
            const SizedBox(width: 8),
            Expanded(child: Text(t.cloudCertTofuWarning, style: ts(11.5, color: Palette.sand, height: 1.4))),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      AccentButton(label: t.cloudCertTrustButton, icon: 'shield', onTap: () => Navigator.of(sheet).pop(true)),
      const SizedBox(height: 8),
      GhostButton(label: t.commonCancel, icon: 'x', onTap: () => Navigator.of(sheet).pop(false)),
    ]),
  );
  return trusted == true;
}

/// Hard-block warning sheet shown when a pinned server certificate changes (possible MitM / interception).
Future<void> showCertMismatchSheet(
  BuildContext context, {
  required String label,
  String? expected,
  String? actual,
  VoidCallback? onForget,
}) =>
    showGlassSheet<void>(
      context,
      title: t.cloudCertMismatchTitle,
      subtitle: t.cloudCertMismatchSub,
      body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(
          depth: 1,
          radius: 16,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              RefIcon('shield', size: 20, color: Palette.red),
              const SizedBox(width: 10),
              Expanded(child: Text(t.cloudCertMismatchBody(label), style: ts(13, height: 1.45))),
            ]),
            if (expected != null && expected.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(t.cloudCertExpectedLabel, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
              const SizedBox(height: 4),
              SelectableText(expected, style: ts(11.5).copyWith(fontFamily: 'monospace', height: 1.35)),
            ],
            if (actual != null && actual.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(t.cloudCertActualLabel, style: ts(11, weight: FontWeight.w600, color: Palette.red)),
              const SizedBox(height: 4),
              SelectableText(actual, style: ts(11.5, color: Palette.red).copyWith(fontFamily: 'monospace', height: 1.35)),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        if (onForget != null) ...[
          GhostButton(
            label: t.cloudForgetServer,
            icon: 'trash',
            onTap: () {
              Navigator.of(sheet).pop();
              onForget();
            },
          ),
          const SizedBox(height: 8),
        ],
        AccentButton(label: t.commonClose, icon: 'x', onTap: () => Navigator.of(sheet).pop()),
      ]),
    );

/// Connects a saved server on explicit user action (nothing connects automatically).
/// Prompts for a password when `rememberPassword == false`, blocks with [showCertMismatchSheet] if
/// the pinned certificate changed, and reloads places on success.
Future<bool> connectSavedServer(
  BuildContext context,
  LiveCore core,
  SavedServerInfo server,
  ValueChanged<String> notice,
) async {
  if (server.connected) return true;
  final services = core.services;
  Uint8List? secret;
  if (!server.rememberPassword) {
    final entered = await _askServerPassword(context, server);
    if (entered == null || !context.mounted) return false;
    secret = entered;
  }
  try {
    await services.connectServer(server.id, secret: secret);
    await core.reloadPlaces();
    Haptics.success();
    notice(t.cloudConnectedNotice(server.label));
    return true;
  } on CertMismatch {
    Haptics.error();
    String? actual;
    try {
      actual = (await services.probeServerCert(server.url)).sha256Colon;
    } catch (_) {}
    if (context.mounted) {
      await showCertMismatchSheet(
        context,
        label: server.label,
        expected: server.pinnedCert,
        actual: actual,
        onForget: () async {
          try {
            await services.forgetPlace(server.id);
            await core.reloadPlaces();
            notice(t.cloudForgotten(server.label));
          } catch (_) {
            notice(t.cloudForgetBusy(server.label));
          }
        },
      );
    }
    return false;
  } on PasswordNeeded {
    Haptics.error();
    notice(t.cloudLoginRefused);
    return false;
  } catch (_) {
    notice(t.cloudConnectFailed);
    return false;
  } finally {
    secret?.fillRange(0, secret.length, 0);
  }
}

Future<Uint8List?> _askServerPassword(BuildContext context, SavedServerInfo server) => showGlassSheet<Uint8List>(
      context,
      title: t.cloudEnterPasswordTitle,
      subtitle: t.cloudEnterPasswordSub(server.label, server.user),
      avoidKeyboard: true,
      body: (sheet) => _ServerPasswordForm(
        onSubmit: (bytes) => Navigator.of(sheet).pop(bytes),
      ),
    );

class _ServerPasswordForm extends StatefulWidget {
  const _ServerPasswordForm({required this.onSubmit});
  final ValueChanged<Uint8List> onSubmit;

  @override
  State<_ServerPasswordForm> createState() => _ServerPasswordFormState();
}

class _ServerPasswordFormState extends State<_ServerPasswordForm> {
  final _controller = TextEditingController();
  var _shown = false;

  @override
  void dispose() {
    _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.isEmpty) return;
    final out = Uint8List.fromList(utf8.encode(_controller.text));
    _controller.clear();
    widget.onSubmit(out);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Glass2(
            depth: 1,
            radius: 14,
            padding: const EdgeInsets.only(left: 14, right: 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  obscureText: !_shown,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  style: ts(14.5),
                  cursorColor: Palette.accent,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(border: InputBorder.none, hintText: t.commonPassword),
                ),
              ),
              Pressable(
                onTap: () => setState(() => _shown = !_shown),
                child: SizedBox(
                  width: 60,
                  height: 52,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    PeekEye(open: _shown, color: Palette.text, size: 28),
                    Text(_shown ? t.commonHide : t.commonShow, style: ts(10)),
                  ]),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          AccentButton(label: t.commonConnect, icon: 'lock', onTap: _submit),
        ],
      );
}

/// Own servers on the real core: WebDAV and Nextcloud become places in Files.
/// Files move to and from them by hand as background jobs; nothing goes to the network without
/// the owner's command.
class LiveServers extends StatefulWidget {
  const LiveServers({super.key, required this.core, required this.notice});
  final LiveCore core;
  final void Function(String) notice;

  @override
  State<LiveServers> createState() => _LiveServersState();
}

class _LiveServersState extends State<LiveServers> {
  CoreServices get services => widget.core.services;
  late Future<List<SavedServerInfo>> data = _load();

  Future<List<SavedServerInfo>> _load() => services.savedServers();

  void _reload() => setState(() => data = _load());

  Widget _section(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(label.toUpperCase(), style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SavedServerInfo>>(
        future: data,
        builder: (context, snap) {
          final all = snap.data ?? const <SavedServerInfo>[];
          final connectedCount = all.where((s) => s.connected).length;
          final subtitle = all.isEmpty
              ? t.cloudNoConnections
              : connectedCount > 0
                  ? t.cloudConnectedCount(connectedCount)
                  : t.cloudSavedCount(all.length);
          return ToolScaffold(
            title: t.cloudTitle,
            subtitle: subtitle,
            body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _TrustNote(),
              const SizedBox(height: 10),
              if (!snap.hasData)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
              else if (all.isEmpty)
                EmptyState(icon: 'cloud', title: t.cloudNoConnections, remark: t.cloudEmptyRemark)
              else ...[
                _section(t.cloudServers),
                GlassList(children: [
                  for (final s in all)
                    GlassRow(
                      icon: 'cloud',
                      title: s.label,
                      subtitle: s.connected
                          ? t.cloudConnectedInFiles
                          : (s.rememberPassword ? t.cloudTapToConnect : t.cloudAskPasswordSub),
                      tint: s.connected ? Palette.green : Palette.faint,
                      onTap: () => _serverSheet(s),
                    ),
                ]),
              ],
              _section(t.commonConnect),
              GlassList(children: [
                GlassRow(icon: 'cloud', title: 'WebDAV', subtitle: t.cloudWebdavSubtitle, tint: Palette.blue, onTap: () => _connect(nextcloud: false)),
                GlassRow(icon: 'nextcloud', title: 'Nextcloud', subtitle: t.cloudNextcloudSubtitle, tint: Palette.blue, onTap: () => _connect(nextcloud: true)),
              ]),
              const SizedBox(height: 10),
              Text(t.cloudPasswordNote, textAlign: TextAlign.center, style: ts(11.5, color: Palette.faint)),
            ]),
          );
        },
      );

  void _connect({required bool nextcloud}) {
    showGlassSheet<void>(
      context,
      title: nextcloud ? 'Nextcloud' : 'WebDAV',
      subtitle: nextcloud ? t.cloudNextcloudSheetSubtitle : t.cloudWebdavSheetSubtitle,
      avoidKeyboard: true,
      body: (sheet) => _ConnectServerForm(
        nextcloud: nextcloud,
        core: widget.core,
        onConnected: (name) {
          if (sheet.mounted) Navigator.of(sheet).pop();
          Haptics.success();
          widget.notice(t.cloudConnectedNotice(name));
          _reload();
        },
      ),
    );
  }

  void _serverSheet(SavedServerInfo s) => showGlassSheet<void>(
        context,
        title: s.label,
        subtitle: '${t.cloudWebdavServer} · ${s.rememberPassword ? t.cloudPasswordRemember : t.cloudPasswordAskEveryTime}',
        body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (s.pinnedCert case final pin?) ...[
            Glass2(
              depth: 1,
              radius: 14,
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.cloudCertPinnedLabel, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
                const SizedBox(height: 4),
                SelectableText(pin, style: ts(11).copyWith(fontFamily: 'monospace', height: 1.35)),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          GlassList(children: [
            if (s.connected) ...[
              GlassRow(
                icon: 'folder',
                title: t.cloudOpenInFiles,
                tint: Palette.blue,
                onTap: () {
                  Navigator.of(sheet).pop();
                  Navigator.of(context).pop();
                  showInFiles(context, s.id, '');
                },
              ),
              GlassRow(
                icon: 'lock',
                title: t.cloudDisconnect,
                subtitle: t.cloudDisconnectSub,
                tint: Palette.sand,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(_disconnect(s));
                },
              ),
            ] else
              GlassRow(
                icon: 'cloud',
                title: t.commonConnect,
                subtitle: s.rememberPassword ? t.cloudTapToConnect : t.cloudAskPasswordSub,
                tint: Palette.green,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(connectSavedServer(context, widget.core, s, widget.notice).then((_) => _reload()));
                },
              ),
            GlassRow(
              icon: 'x',
              title: t.cloudForgetServer,
              subtitle: t.cloudForgetSubtitle,
              tint: Palette.red,
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(_forget(s.id, s.label));
              },
            ),
          ]),
        ]),
      );

  Future<void> _disconnect(SavedServerInfo s) async {
    try {
      await services.disconnectServer(s.id);
      await widget.core.reloadPlaces();
      widget.notice(t.cloudDisconnectedNotice(s.label));
    } catch (_) {
      widget.notice(t.cloudDisconnectBusy(s.label));
    }
    _reload();
  }

  Future<void> _forget(String id, String label) async {
    try {
      await services.forgetPlace(id);
      await widget.core.reloadPlaces();
      widget.notice(t.cloudForgotten(label));
    } catch (_) {
      widget.notice(t.cloudForgetBusy(label));
    }
    _reload();
  }
}

/// The one rule of the cloud space, shown on the screen and when connecting.
class _TrustNote extends StatelessWidget {
  const _TrustNote();

  @override
  Widget build(BuildContext context) => Glass2(
        depth: 1,
        radius: 16,
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RefIcon('shield', size: 18, color: Palette.sand),
            const SizedBox(width: 10),
            Expanded(child: Text(t.cloudTrustNote, style: ts(12, color: Palette.faint))),
          ],
        ),
      );
}

class _ConnectServerForm extends StatefulWidget {
  const _ConnectServerForm({required this.nextcloud, required this.core, required this.onConnected});
  final bool nextcloud;
  final LiveCore core;
  final ValueChanged<String> onConnected;

  @override
  State<_ConnectServerForm> createState() => _ConnectServerFormState();
}

class _ConnectServerFormState extends State<_ConnectServerForm> {
  final _url = TextEditingController(text: 'https://');
  final _user = TextEditingController();
  final _secret = TextEditingController();
  String? _error;
  var _busy = false;
  var _shown = false;
  var _passwordMode = 'remember';

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _secret.clear();
    _secret.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, String label, {bool hidden = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Glass2(
          depth: 1,
          radius: 14,
          padding: EdgeInsets.only(left: 14, right: hidden ? 6 : 14),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: c,
                enabled: !_busy,
                obscureText: hidden && !_shown,
                enableSuggestions: !hidden,
                autocorrect: false,
                enableIMEPersonalizedLearning: !hidden,
                style: ts(14),
                cursorColor: Palette.accent,
                decoration: InputDecoration(border: InputBorder.none, labelText: label, labelStyle: ts(12.5, color: Palette.faint)),
              ),
            ),
            if (hidden)
              Pressable(
                onTap: () => setState(() => _shown = !_shown),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: PeekEye(open: _shown, color: Palette.faint, size: 22),
                ),
              ),
          ]),
        ),
      );

  Future<void> _submit() async {
    if (_busy) return;
    final services = widget.core.services;
    var address = _url.text.trim();
    if (widget.nextcloud && !address.contains('/remote.php/')) {
      address = '${address.replaceAll(RegExp(r'/+$'), '')}/remote.php/dav/files/${Uri.encodeComponent(_user.text.trim())}/';
    }
    final remember = _passwordMode == 'remember';
    final bytes = Uint8List.fromList(utf8.encode(_secret.text));
    setState(() { _busy = true; _error = null; });
    try {
      String? pinnedHex;
      if (address.startsWith('https://')) {
        final probe = await services.probeServerCert(address);
        if (!mounted) return;
        if (!probe.trustedByCa) {
          final approved = await showCustomCertConfirmSheet(context, probe);
          if (!approved || !mounted) return;
          pinnedHex = probe.sha256Hex;
        }
      }
      final place = await services.attachWebdavWithOptions(
        address,
        _user.text.trim(),
        bytes,
        rememberPassword: remember,
        certSha256: pinnedHex,
      );
      _secret.clear();
      await widget.core.reloadPlaces();
      if (mounted) widget.onConnected(place.name);
    } on CertMismatch {
      if (mounted) setState(() => _error = t.cloudCertMismatchSub);
    } on PasswordNeeded {
      if (mounted) setState(() => _error = t.cloudLoginRefused);
    } catch (_) {
      if (mounted) setState(() => _error = t.cloudConnectFailed);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final remember = _passwordMode == 'remember';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _TrustNote(),
      const SizedBox(height: 10),
      _field(_url, widget.nextcloud ? t.cloudServerAddress : t.cloudAddressHttps),
      _field(_user, t.cloudLogin),
      _field(_secret, widget.nextcloud ? t.cloudAppPassword : t.commonPassword, hidden: true),
      const SizedBox(height: 4),
      Text(t.cloudPasswordModeTitle, style: ts(12, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Segmented(
        options: [('remember', t.cloudPasswordRemember), ('ask', t.cloudPasswordAskEveryTime)],
        value: _passwordMode,
        onChanged: (v) => setState(() => _passwordMode = v as String),
      ),
      const SizedBox(height: 6),
      Text(
        remember ? t.cloudPasswordRememberNote : t.cloudPasswordAskNote,
        style: ts(11.5, color: Palette.faint, height: 1.35),
      ),
      const SizedBox(height: 10),
      if (_error case final e?) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(e, style: ts(12, color: Palette.sand))),
      AccentButton(label: _busy ? t.cloudConnecting : t.commonConnect, icon: 'check', onTap: _submit),
    ]);
  }
}
