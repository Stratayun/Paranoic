import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/l10n.dart';

const double kDocZoomMin = 0.50;
const double kDocZoomMax = 2.00;

double clampDocZoom(double v) => ((v.clamp(kDocZoomMin, kDocZoomMax) * 20).round() / 20.0).clamp(kDocZoomMin, kDocZoomMax);

/// Compact percentage button for document bottom bars and toolbars.
class ZoomPill extends StatelessWidget {
  const ZoomPill({super.key, required this.zoom, required this.active, required this.onTap});
  final double zoom;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pct = (zoom * 100).round();
    final highlighted = active || pct != 100;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: highlighted ? Palette.accentWash : Palette.text.withValues(alpha: .08),
          border: Border.all(color: highlighted ? Palette.accent.withValues(alpha: .42) : Palette.text.withValues(alpha: .14)),
        ),
        child: Text('$pct%', style: ts(11.5, weight: FontWeight.w700, color: highlighted ? Palette.accent : Palette.text)),
      ),
    );
  }
}

/// Floating 50% – 200% zoom control strip shared across PDF, EPUB/Office, and Markdown/Text viewers.
class DocumentZoomBar extends StatelessWidget {
  const DocumentZoomBar({super.key, required this.zoom, required this.onChanged});
  final double zoom;
  final ValueChanged<double> onChanged;

  void _step(double delta) {
    Haptics.tap();
    onChanged(clampDocZoom(zoom + delta));
  }

  @override
  Widget build(BuildContext context) {
    final pct = (zoom * 100).round();
    return Glass2(
      radius: 22,
      liveBlur: true,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(children: [
        _StepBtn(label: '−', enabled: zoom > kDocZoomMin + 0.001, onTap: () => _step(-0.10)),
        Expanded(
          child: GlassSlider(
            value: zoom.clamp(kDocZoomMin, kDocZoomMax),
            min: kDocZoomMin,
            max: kDocZoomMax,
            divisions: 30,
            onChanged: (v) => onChanged(clampDocZoom(v)),
          ),
        ),
        _StepBtn(label: '+', enabled: zoom < kDocZoomMax - 0.001, onTap: () => _step(0.10)),
        const SizedBox(width: 6),
        Pressable(
          onTap: () {
            if (pct == 100) return;
            Haptics.tap();
            onChanged(1.0);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              color: pct == 100 ? Palette.text.withValues(alpha: .06) : Palette.accentWash,
              border: Border.all(color: pct == 100 ? Palette.text.withValues(alpha: .12) : Palette.accent.withValues(alpha: .35)),
            ),
            child: Text('$pct%', style: ts(11.5, weight: FontWeight.w700, color: pct == 100 ? Palette.faint : Palette.accent)),
          ),
        ),
      ]),
    );
  }
}

class _StepBtn extends StatelessWidget {
  const _StepBtn({required this.label, required this.enabled, required this.onTap});
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: enabled ? 1 : .35,
        child: Pressable(
          onTap: enabled ? onTap : () {},
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Palette.text.withValues(alpha: .08),
              border: Border.all(color: Palette.text.withValues(alpha: .12)),
            ),
            child: Center(child: Text(label, style: ts(17, weight: FontWeight.w600, color: Palette.text))),
          ),
        ),
      );
}

/// Reusable 50% – 200% zoom slider + preset chips for document «More» menus.
class DocumentZoomMenuSection extends StatelessWidget {
  const DocumentZoomMenuSection({super.key, required this.zoom, required this.onChanged, this.title});
  final double zoom;
  final ValueChanged<double> onChanged;
  /// «Масштаб» when not given.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final pct = (zoom * 100).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(title ?? t.viewerZoom, style: ts(13, weight: FontWeight.w600))),
        Text('$pct%', style: ts(12, weight: FontWeight.w600, color: pct == 100 ? Palette.faint : Palette.accent)),
      ]),
      GlassSlider(
        value: zoom.clamp(kDocZoomMin, kDocZoomMax),
        min: kDocZoomMin,
        max: kDocZoomMax,
        divisions: 30,
        onChanged: (v) => onChanged(clampDocZoom(v)),
      ),
      const SizedBox(height: 4),
      Row(children: [
        for (final p in const [0.5, 0.75, 1.0, 1.5, 2.0]) ...[
          if (p != 0.5) const SizedBox(width: 6),
          Expanded(
            child: GlassChip(
              label: '${(p * 100).round()}%',
              selected: (zoom - p).abs() < 0.025,
              onTap: () => onChanged(p),
            ),
          ),
        ],
      ]),
    ]);
  }
}
