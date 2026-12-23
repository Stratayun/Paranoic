import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/services/diagnostics_hub.dart';
import 'package:paranoic/design/l10n.dart';

export 'package:paranoic/design/controls.dart' show appNavigatorKey;

final _toast = ValueNotifier<({int id, String text, DiagEvent? error})?>(null);
var _id = 0;

/// Shows a short message above every screen, tools and viewers included.
void notify(String text) {
  final id = ++_id;
  _toast.value = (id: id, text: text, error: null);
  Future.delayed(const Duration(milliseconds: 2600), () {
    if (_toast.value?.id == id) _toast.value = null;
  });
}

/// Records a structured, sanitized error in [DiagnosticsHub] and shows an interactive error toast
/// with a one-tap «Подробнее» action to inspect the error code, hint, and technical trace.
/// Pass [diagSummary] when [summary] contains a user-visible name (e.g. a vault title) so the
/// diagnostic report stays strictly free of personal names.
void notifyError({
  required String layer,
  required String code,
  required String summary,
  String? diagSummary,
  Object? error,
  StackTrace? stack,
  String? hint,
  DiagSeverity severity = DiagSeverity.error,
}) {
  final event = DiagnosticsHub.recordError(
    layer: layer,
    code: code,
    summary: diagSummary ?? summary,
    error: error,
    stack: stack,
    hint: hint,
    severity: severity,
  );
  Haptics.error();
  final id = ++_id;
  _toast.value = (id: id, text: summary, error: event);
  Future.delayed(const Duration(milliseconds: 5200), () {
    if (_toast.value?.id == id) _toast.value = null;
  });
}

/// Opens a detailed Glass bottom sheet for a single [DiagEvent] with 1-tap Copy.
void showDiagEventDetails(BuildContext context, DiagEvent event) {
  final navCtx = Navigator.maybeOf(context)?.context ?? appNavigatorKey.currentContext;
  if (navCtx == null || !navCtx.mounted) return;
  final sevColor = switch (event.severity) {
    DiagSeverity.fatal || DiagSeverity.error => const Color(0xFFE7A5A5),
    DiagSeverity.warn => Palette.sand,
    DiagSeverity.info => Palette.blue,
  };
  showGlassSheet<void>(
    navCtx,
    title: event.code,
    subtitle: '${event.timeLabel} · ${event.layer.toUpperCase()} · ${event.severityTag}',
    body: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Glass2(
          depth: 1,
          radius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                StatusDot(sevColor, size: 7),
                const SizedBox(width: 8),
                Expanded(child: Text(event.summary, style: ts(14, weight: FontWeight.w600))),
              ]),
              if (event.hint case final h?) ...[
                const SizedBox(height: 10),
                Text(h, style: ts(12.5, color: Palette.accent)),
              ],
              if (event.detail.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(t.errorCause, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
                const SizedBox(height: 3),
                SelectableText(event.detail, style: ts(12, color: Palette.text.withValues(alpha: .88))),
              ],
              if (event.stack.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(t.errorStack, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
                const SizedBox(height: 3),
                SelectableText(event.stack, style: ts(11, color: Palette.faint)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: AccentButton(
              label: t.errorCopy,
              icon: 'copy',
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: event.formatPlain()));
                if (sheet.mounted) Navigator.of(sheet).pop();
                notify(t.errorCopied);
              },
            ),
          ),
        ]),
      ],
    ),
  );
}

/// Hosts the message above the navigator, so it is visible on whatever screen is open.
class ToastHost extends StatelessWidget {
  const ToastHost({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(children: [
        child,
        ValueListenableBuilder(
          valueListenable: _toast,
          builder: (context, toast, _) {
            if (toast == null) return const SizedBox();
            final err = toast.error;
            final card = TweenAnimationBuilder<double>(
              key: ValueKey(toast.id),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (context, v, child) => Transform.translate(
                offset: Offset(0, 24 * (1 - v)),
                child: Transform.scale(scale: .9 + .1 * v, child: child),
              ),
              child: Glass2(
                radius: 18,
                padding: EdgeInsets.fromLTRB(14, 10, err != null ? 10 : 14, 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (err != null) ...[
                      StatusDot(
                        err.severity == DiagSeverity.warn ? Palette.sand : const Color(0xFFE7A5A5),
                        size: 7,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        toast.text,
                        textAlign: err != null ? TextAlign.left : TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ts(13).copyWith(decoration: TextDecoration.none),
                      ),
                    ),
                    if (err != null) ...[
                      const SizedBox(width: 10),
                      Pressable(
                        onTap: () {
                          final navCtx = Navigator.maybeOf(context)?.context ?? appNavigatorKey.currentContext;
                          _toast.value = null;
                          if (navCtx != null && navCtx.mounted) {
                            showDiagEventDetails(navCtx, err);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            color: Palette.accent.withValues(alpha: .18),
                            border: Border.all(color: Palette.accent.withValues(alpha: .38)),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            RefIcon('info', size: 13, color: Palette.accent),
                            const SizedBox(width: 4),
                            Text(t.commonDetails, style: ts(11.5, weight: FontWeight.w600, color: Palette.accent).copyWith(decoration: TextDecoration.none)),
                          ]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
            return Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 96,
              child: err != null
                  ? Center(child: BackdropGroup(child: card))
                  : IgnorePointer(child: Center(child: BackdropGroup(child: card))),
            );
          },
        ),
      ]);
}
