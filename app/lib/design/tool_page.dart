import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';

/// Opens a full screen tool or viewer with the app's one transition: it rises a little and comes into focus.
Future<T?> pushTool<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, _, _) => page,
      transitionsBuilder: (context, a, _, child) {
        final curved = CurvedAnimation(parent: a, curve: Ease.page, reverseCurve: Curves.easeIn);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    ));

/// Screen-level horizontal swipe gesture host:
/// - Right half swiped left (`←`): Back (step-by-step all the way back to Home).
/// - Left half swiped right (`→`): Forward (step forward in folder or tab history).
class SwipeNavHost extends StatefulWidget {
  const SwipeNavHost({
    super.key,
    required this.child,
    this.onBack,
    this.onForward,
  });

  final Widget child;
  final VoidCallback? onBack;
  final VoidCallback? onForward;

  @override
  State<SwipeNavHost> createState() => _SwipeNavHostState();
}

class _SwipeNavHostState extends State<SwipeNavHost> {
  double _startX = 0;
  double _dx = 0;
  int _dir = 0; // -1 = right->left (back), +1 = left->right (forward)

  void _reset() {
    if (_dx != 0 || _dir != 0) {
      setState(() {
        _dx = 0;
        _dir = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final progress = (_dx.abs() / 64.0).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) {
        _startX = d.globalPosition.dx;
        _dx = 0;
        _dir = 0;
      },
      onHorizontalDragUpdate: (d) {
        final next = _dx + d.delta.dx;
        final isBack = next < -8 && _startX >= width * 0.45 && widget.onBack != null;
        final isFwd = next > 8 && _startX <= width * 0.55 && widget.onForward != null;
        final nextDir = isBack ? -1 : (isFwd ? 1 : 0);
        if (nextDir != 0 || _dir != 0) {
          setState(() {
            _dx = nextDir == 0 ? 0 : next;
            _dir = nextDir;
          });
        } else {
          _dx = next;
        }
      },
      onHorizontalDragCancel: _reset,
      onHorizontalDragEnd: (d) {
        final vx = d.primaryVelocity ?? 0;
        final triggeredBack = _dir == -1 && (_dx <= -52 || vx <= -420);
        final triggeredFwd = _dir == 1 && (_dx >= 52 || vx >= 420);
        _reset();
        if (triggeredBack && widget.onBack != null) {
          Haptics.tap();
          widget.onBack!();
        } else if (triggeredFwd && widget.onForward != null) {
          Haptics.tap();
          widget.onForward!();
        }
      },
      child: Stack(
        children: [
          widget.child,
          if (_dir == -1 && progress > 0.08)
            Positioned(
              right: 8 + progress * 10,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Center(
                  child: Opacity(
                    opacity: progress,
                    child: Glass2(
                      depth: 1,
                      radius: 20,
                      padding: const EdgeInsets.all(10),
                      child: RefIcon('back', size: 18, color: progress >= 0.85 ? Palette.accent : Palette.text),
                    ),
                  ),
                ),
              ),
            ),
          if (_dir == 1 && progress > 0.08)
            Positioned(
              left: 8 + progress * 10,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Center(
                  child: Opacity(
                    opacity: progress,
                    child: Glass2(
                      depth: 1,
                      radius: 20,
                      padding: const EdgeInsets.all(10),
                      child: RefIcon('next', size: 18, color: progress >= 0.85 ? Palette.accent : Palette.text),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The frame of every tool and viewer: the living backdrop, a glass bar with back, title and actions, and the body.
class ToolScaffold extends StatelessWidget {
  const ToolScaffold({super.key, required this.title, this.subtitle, this.actions = const [], required this.body, this.bottom,
    this.chrome = true, this.scroll = true, this.maxWidth = 980});
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget body;
  /// A bar pinned to the bottom, such as a selection or a page slider.
  final Widget? bottom;
  /// False hides the top bar (focus and reading modes).
  final bool chrome;
  final bool scroll;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final content = ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: body);
    return SwipeNavHost(
      onBack: () => Navigator.of(context).maybePop(),
      child: Material(type: MaterialType.transparency, child: BackdropGroup(child: Stack(children: [
        const Positioned.fill(child: AuroraBackdrop()),
        Positioned.fill(child: Column(children: [
          AnimatedSize(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, child: chrome
              ? Padding(padding: EdgeInsets.fromLTRB(10, pad.top + 10, 10, 0), child: Center(child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth), child: RepaintBoundary(child: Glass2(radius: 22, padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                    child: Row(children: [
                      ToolButton(icon: 'back', onTap: () => Navigator.of(context).maybePop()),
                      const SizedBox(width: 6),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, weight: FontWeight.w600)),
                        if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint)),
                      ])),
                      ...actions,
                    ]))))))
              : SizedBox(width: double.infinity, height: pad.top)),
          Expanded(child: scroll
              ? SingleChildScrollView(padding: EdgeInsets.fromLTRB(10, 12, 10, pad.bottom + (bottom == null ? 24 : 110)),
                  child: Center(child: content))
              : Padding(padding: const EdgeInsets.fromLTRB(10, 12, 10, 0), child: Center(child: content))),
        ])),
        if (bottom != null) Positioned(left: 10, right: 10, bottom: pad.bottom + 12, child: Center(child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth), child: RepaintBoundary(child: bottom)))),
      ]))),
    );
  }
}

/// A round icon button for tool bars.
class ToolButton extends StatelessWidget {
  const ToolButton({super.key, required this.icon, required this.onTap, this.active = false, this.size = 40});
  final String icon;
  final VoidCallback onTap;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: AnimatedContainer(duration: const Duration(milliseconds: 200),
      width: size, height: size, decoration: BoxDecoration(borderRadius: BorderRadius.circular(size / 2.6),
          gradient: active ? Palette.accentFill : null),
      child: Center(child: RefIcon(icon, size: size * .46, color: active ? Palette.ink : Palette.text))));
}

/// A calm empty state: an icon, a line and a dry remark.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.remark});
  final String icon, title;
  final String? remark;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 36), child: Column(children: [
        Container(width: 64, height: 64, decoration: BoxDecoration(shape: BoxShape.circle, color: Palette.text.withValues(alpha: .07),
            border: Border.all(color: Palette.text.withValues(alpha: .14))),
            child: Center(child: RefIcon(icon, size: 28, color: Palette.faint))),
        const SizedBox(height: 12),
        Text(title, textAlign: TextAlign.center, style: ts(15, weight: FontWeight.w600)),
        if (remark != null) ...[const SizedBox(height: 3), Text(remark!, textAlign: TextAlign.center, style: ts(12.5, color: Palette.faint))],
      ]));
}

/// A bottom bar of labelled actions, as in the reference's file and viewer bars.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.items, this.leading});
  final List<(String, String, VoidCallback)> items;
  final Widget? leading;

  Widget _wrap(Widget child) => leading == null ? Expanded(child: child) : SizedBox(width: 64, child: child);

  @override
  Widget build(BuildContext context) => Glass2(radius: 24, liveBlur: true, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6), child: Row(children: [
        if (leading != null) Expanded(child: Padding(padding: const EdgeInsets.only(left: 8), child: leading!)),
        for (final (icon, label, onTap) in items)
          _wrap(Pressable(onTap: onTap, child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6), child: Column(mainAxisSize: MainAxisSize.min, children: [
              RefIcon(icon, size: 20, color: Palette.text),
              const SizedBox(height: 3),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(10.5)),
            ])))),
      ]));
}
