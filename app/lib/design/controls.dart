import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/l10n.dart';

/// A page title with an optional line under it.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 12), child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(24, weight: FontWeight.w700)),
          if (subtitle != null) Text(subtitle!, style: ts(12.5, color: Palette.faint)),
        ])),
        ?trailing,
      ]));
}

/// A section heading inside a page.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 10), child: Row(children: [
        Expanded(child: Text(title, style: ts(15, weight: FontWeight.w600))),
        if (action != null) Pressable(onTap: onAction ?? () {}, child: Row(children: [
          Text(action!, style: ts(12, color: Palette.faint)),
          const SizedBox(width: 3),
          RefIcon('chev', size: 13, color: Palette.faint),
        ])),
      ]));
}

/// A round icon in a soft disc, tinted.
class IconDisc extends StatelessWidget {
  const IconDisc(this.icon, {super.key, this.color, this.size = 40});
  final String icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Palette.text;
    return Container(width: size, height: size, decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * .34),
        color: c.withValues(alpha: .13), border: Border.all(color: c.withValues(alpha: .28))),
        child: Center(child: RefIcon(icon, size: size * .5, color: c)));
  }
}

/// A row of a glass list: icon, title, subtitle and a trailing widget or chevron.
class GlassRow extends StatelessWidget {
  const GlassRow({super.key, required this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.tint, this.subtitleLines = 2});
  final String icon;
  final String title;
  final String? subtitle;
  final int? subtitleLines;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final row = Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11), child: Row(children: [
      IconDisc(icon, color: tint, size: 36),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: ts(14, weight: FontWeight.w500)),
        if (subtitle != null) Text(subtitle!, maxLines: subtitleLines, overflow: subtitleLines == null ? null : TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint)),
      ])),
      const SizedBox(width: 8),
      trailing ?? RefIcon('chev', size: 15, color: Palette.faint),
    ]));
    return onTap == null ? row : Pressable(onTap: onTap!, child: row);
  }
}

/// A glass card holding rows separated by hairlines.
class GlassList extends StatelessWidget {
  const GlassList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Glass2(depth: 1, radius: 20, child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Container(height: 1, margin: const EdgeInsets.only(left: 60), color: Palette.text.withValues(alpha: .08)),
          children[i],
        ],
      ]));
}

/// The on/off switch: an accent track with a sliding knob.
class GlassSwitch extends StatelessWidget {
  const GlassSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Pressable(onTap: () => onChanged(!value), child: AnimatedContainer(
        duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, width: 46, height: 27, padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: value ? Palette.accentFill : null,
            color: value ? null : Palette.text.withValues(alpha: .14), border: Border.all(color: Palette.text.withValues(alpha: .18))),
        child: AnimatedAlign(duration: const Duration(milliseconds: 260), curve: Curves.easeOutBack,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(width: 21, height: 21, decoration: BoxDecoration(shape: BoxShape.circle, color: value ? Palette.ink : Palette.muted,
              boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))]))),
      ));
}

/// A slider with an accent track and a glowing thumb.
class GlassSlider extends StatelessWidget {
  const GlassSlider({super.key, required this.value, required this.onChanged, this.onChangeStart, this.onChangeEnd,
    this.min = 0, this.max = 1, this.divisions});
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart, onChangeEnd;

  @override
  Widget build(BuildContext context) => SliderTheme(
        data: SliderThemeData(trackHeight: 5, activeTrackColor: Palette.accent, inactiveTrackColor: Palette.text.withValues(alpha: .15),
          thumbColor: Palette.accent, overlayColor: Palette.accent.withValues(alpha: .15), showValueIndicator: ShowValueIndicator.never,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9, elevation: 3), tickMarkShape: SliderTickMarkShape.noTickMark),
        child: Slider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged,
            onChangeStart: onChangeStart, onChangeEnd: onChangeEnd),
      );
}

/// A pill chip; the selected one carries the accent fill.
class GlassChip extends StatelessWidget {
  const GlassChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? icon;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: AnimatedContainer(duration: const Duration(milliseconds: 200),
      height: 34, padding: const EdgeInsets.symmetric(horizontal: 13), alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(17), gradient: selected ? Palette.accentFill : null,
          color: selected ? null : Palette.text.withValues(alpha: .08),
          border: Border.all(color: selected ? Colors.transparent : Palette.text.withValues(alpha: .16))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[RefIcon(icon!, size: 13, color: selected ? Palette.ink : Palette.text), const SizedBox(width: 5)],
        Text(label, style: ts(12, weight: FontWeight.w500, color: selected ? Palette.ink : Palette.text)),
      ])));
}

/// A wide accent button.
class AccentButton extends StatelessWidget {
  const AccentButton({super.key, required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback onTap;
  final String? icon;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Container(height: 44, padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), gradient: Palette.accentFill,
          boxShadow: [BoxShadow(color: Palette.accent.withValues(alpha: .25), blurRadius: 16)]),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (icon != null) ...[RefIcon(icon!, size: 17, color: Palette.ink), const SizedBox(width: 8)],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w600, color: Palette.ink))),
      ])));
}

/// A quiet glass button.
class GhostButton extends StatelessWidget {
  const GhostButton({super.key, required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback onTap;
  final String? icon;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Glass2(depth: 1, radius: 15, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (icon != null) ...[RefIcon(icon!, size: 17, color: Palette.text), const SizedBox(width: 8)],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w500))),
      ])));
}

/// Switches between panes that hold glass without fading: the new pane slides in a little, the old one leaves at once.
class PaneSwitcher extends StatelessWidget {
  const PaneSwitcher({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(duration: const Duration(milliseconds: 260), switchInCurve: Ease.page,
      layoutBuilder: (current, _) => current ?? const SizedBox(),
      transitionBuilder: (child, a) => AnimatedBuilder(animation: a, child: child,
          builder: (context, child) => Transform.translate(offset: Offset(0, 14 * (1 - a.value)), child: child)),
      child: child);
}

/// Root navigator key used by global overlays mounted above the Navigator (such as ToastHost).
final appNavigatorKey = GlobalKey<NavigatorState>();

/// A bottom sheet of glass with a grab handle, rising from the bottom.
Future<T?> showGlassSheet<T>(BuildContext context, {required String title, String? subtitle, required Widget Function(BuildContext) body, bool avoidKeyboard = false}) {
  final navCtx = Navigator.maybeOf(context)?.context ?? appNavigatorKey.currentContext;
  if (navCtx == null || !navCtx.mounted) return Future<T?>.value(null);
  return showGeneralDialog<T>(
      context: navCtx, barrierDismissible: true, barrierLabel: t.commonClose, barrierColor: const Color(0x55000000),
      transitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (context, a, _, child) {
        final t = Curves.easeOutCubic.transform(a.value);
        // No fade: glass under a fading layer has nothing to blur and flashes dark. The sheet slides in whole.
        return FractionalTranslation(translation: Offset(0, 1 - t), child: child);
      },
      pageBuilder: (context, _, _) => Align(alignment: Alignment.bottomCenter, child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(padding: EdgeInsets.fromLTRB(8, 0, 8, MediaQuery.paddingOf(context).bottom + 8 +
            (avoidKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0)), child: Material(
          type: MaterialType.transparency, child: BackdropGroup(child: Glass2(radius: 28, liveBlur: true, padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 38, height: 4, margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: Palette.text.withValues(alpha: .4)))),
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: ts(16, weight: FontWeight.w600)),
                  if (subtitle != null) Text(subtitle, style: ts(12, color: Palette.faint)),
                ])),
                Pressable(onTap: () => Navigator.of(context).pop(), child: Padding(padding: const EdgeInsets.all(6),
                    child: RefIcon('x', size: 20, color: Palette.text))),
              ]),
              const SizedBox(height: 12),
              Flexible(child: SingleChildScrollView(child: body(context))),
            ]))))),
      )),
    );
}
