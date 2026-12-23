import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/services/app_start.dart';
import 'package:paranoic/services/diagnostics_hub.dart';
import 'package:paranoic/services/native_licenses.dart';
import 'package:paranoic/features/protection/app_lock.dart' show AppLockGate;
import 'package:paranoic/features/welcome/start_failure.dart';
import 'package:paranoic/features/welcome/welcome_flow.dart';
import 'package:paranoic/services/native.dart' show coreFailure;
import 'package:paranoic/shell/glass_shell.dart';
import 'package:paranoic/shell/home_logo.dart' show firstScreenShown;
import 'package:paranoic/design/l10n.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  DiagnosticsHub.install();
  registerNativeLicenses();
  // Decoded pictures kept for reuse: strictly bounded so long scrolling sessions stay light on a phone.
  PaintingBinding.instance.imageCache
    ..maximumSize = 200
    ..maximumSizeBytes = 40 << 20;
  // The system splash stays until our first frame can show the same picture: the mark is decoded beforehand.
  binding.deferFirstFrame();
  unawaited(_decodeMark().whenComplete(binding.allowFirstFrame));
  runApp(const ParanoicApp());
}

Future<void> _decodeMark() {
  final done = Completer<void>();
  final stream = logoImage.resolve(ImageConfiguration.empty);
  void finish() {
    if (!done.isCompleted) done.complete();
  }
  stream.addListener(ImageStreamListener((_, _) => finish(), onError: (_, _) => finish()));
  return done.future.timeout(const Duration(seconds: 1), onTimeout: () {});
}

class ParanoicApp extends StatefulWidget {
  const ParanoicApp({super.key});

  @override
  State<ParanoicApp> createState() => _ParanoicAppState();
}

class _ParanoicAppState extends State<ParanoicApp> {
  LiveCore? _ready;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  Future<void> _boot() async {
    final started = await startCore();
    if (started != null) core = started;
    if (mounted) setState(() => _ready = started);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([appTheme, UiPrefs.blur, UiPrefs.textScale, UiPrefs.motion, UiPrefs.solid, Prefs.welcomeDone, Prefs.language]),
        builder: (context, _) {
          final current = _ready;
          return MaterialApp(
            navigatorKey: appNavigatorKey,
            title: 'Paranoic',
            debugShowCheckedModeBanner: false,
            locale: appLocale(),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationDelegates,
            // Drag with a mouse too, so the preview scrolls the same way on a computer as on a phone.
            // No stretch at the scroll edges: it distorts the layer the glass blurs, and the panels darken while pulled.
            scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet(), overscroll: false),
            theme: ThemeData(brightness: Brightness.dark, fontFamily: fontFamily, scaffoldBackgroundColor: appTheme.value.ground.first),
            // Text size and the motion switch from Settings apply to every screen.
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(UiPrefs.textScale.value),
                disableAnimations: MediaQuery.of(context).disableAnimations || !UiPrefs.motion.value), child: Listener(
                    // Any touch restarts the auto-lock timer.
                    onPointerDown: (_) => userActive(), behavior: HitTestBehavior.translucent, child: LanguageScope(child: ToastHost(child: _BootVeil(
                        ready: current != null || coreFailure != null,
                        settled: current != null && Prefs.get<bool>('system.welcomeDone') ? current.homeSettled : null,
                        child: AppLockGate(bypass: coreFailure != null, child: child!)))))),
            home: switch ((current, coreFailure)) {
              (_, final code?) => StartFailure(code: code),
              (null, null) => const SizedBox.expand(),
              (final ready?, null) => !Prefs.get<bool>('system.welcomeDone') ? WelcomeFlow(core: ready) : GlassShell(core: ready),
            },
          );
        },
      );
}

/// One picture from the tap on the icon to the first screen: the end of the system splash (the assembled mark on the
/// same ground). It lies above everything, the lock screen too, and melts away only when what is below is drawn whole.
class _BootVeil extends StatefulWidget {
  const _BootVeil({required this.ready, required this.settled, required this.child});
  /// The core is open (or failed): there is a screen to show.
  final bool ready;
  /// The first screen has its contents; null when it has nothing to wait for.
  final Future<void>? settled;
  final Widget child;

  @override
  State<_BootVeil> createState() => _BootVeilState();
}

class _BootVeilState extends State<_BootVeil> with SingleTickerProviderStateMixin {
  late final _away = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  late final _fade = ReverseAnimation(CurvedAnimation(parent: _away, curve: Curves.easeOut));
  bool _revealing = false, _fading = false;

  @override
  void initState() {
    super.initState();
    _away.addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(() {});
    });
    _reveal();
  }

  @override
  void didUpdateWidget(covariant _BootVeil old) {
    super.didUpdateWidget(old);
    _reveal();
  }

  void _reveal() {
    if (!widget.ready || _revealing) return;
    _revealing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The first screen is built now, unseen. Its contents get a moment to arrive, never more.
      final settled = widget.settled;
      if (settled != null) {
        await Future.wait([settled, backdropBaked()]).timeout(const Duration(milliseconds: 300), onTimeout: () => const []);
      }
      if (!mounted) return;
      if (!UiPrefs.motion.value) {
        _away.value = 1;
        firstScreenShown.value = true;
        return;
      }
      // The heavy frame is behind: the fade starts on a fresh one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _fading = true);
        unawaited(_away.forward());
        firstScreenShown.value = true;
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  @override
  void dispose() {
    _away.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        widget.child,
        if (!_away.isCompleted)
          // Once it melts, touches already reach the screen below.
          IgnorePointer(
            ignoring: _fading,
            child: ExcludeSemantics(
              child: FadeTransition(
                opacity: _fade,
                child: ColoredBox(
                  color: splashGround,
                  child: Center(
                    child: ScaleTransition(
                      scale: Tween(begin: 1.0, end: 1.12).animate(_away),
                      // The same size as in the system splash.
                      child: RefIcon('logo', size: 184, color: Palette.text),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]);
}

/// The core, once started.
late LiveCore core;
