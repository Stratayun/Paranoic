import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';

/// Global trigger so Settings (or any screen) can replay the guided walkthrough on demand.
final ValueNotifier<int> botTourRequests = ValueNotifier<int>(0);

/// Launches the interactive Paranoic walkthrough from step 0.
void startBotTour() => botTourRequests.value++;

/// Where the floating glass card should anchor so it never covers the highlighted UI area.
enum TourAnchor { bottom, middle, top }

/// Visual cue connecting the spotlight veil to the area being introduced.
enum TourPointer { none, upCenter, upRight, downTab }

/// Single step of the interactive guided walkthrough.
class TourStep {
  const TourStep({
    required this.id,
    required this.tabIndex,
    required this.icon,
    required this.anchor,
    this.pointer = TourPointer.none,
  });

  final String id;
  final int tabIndex;
  final String icon;
  final TourAnchor anchor;
  final TourPointer pointer;

  String get badge => switch (id) {
        'home_gauge' => t.tabHome,
        'files_tab' => t.tabFiles,
        'media_tab' => t.tabMedia,
        'protect_tab' => t.tabSecurity,
        _ => t.filesQuickAccessHeader,
      };

  String get title => switch (id) {
        'home_gauge' => t.tourTitleHomeGauge,
        'files_tab' => t.tourTitleFilesTab,
        'media_tab' => t.tourTitleMediaTab,
        'protect_tab' => t.tourTitleProtectTab,
        _ => t.tourTitleToolsHeader,
      };

  String get speech => switch (id) {
        'home_gauge' => t.tourSpeechHomeGauge,
        'files_tab' => t.tourSpeechFilesTab,
        'media_tab' => t.tourSpeechMediaTab,
        'protect_tab' => t.tourSpeechProtectTab,
        _ => t.tourSpeechToolsHeader,
      };
}

/// Pluggable narration interface kept lightweight for optional future voice guidance.
abstract class TourVoiceNarrator {
  const TourVoiceNarrator();
  Future<void> speak(TourStep step);
  Future<void> stop();
}

/// Default text-only narrator.
class SilentTourNarrator extends TourVoiceNarrator {
  const SilentTourNarrator();
  @override
  Future<void> speak(TourStep step) async {}
  @override
  Future<void> stop() async {}
}

/// Concise 5-step walkthrough across the live tabs of Paranoic.
const List<TourStep> paranoicTourSteps = [
  TourStep(id: 'home_gauge', tabIndex: 0, icon: 'logo', anchor: TourAnchor.bottom, pointer: TourPointer.upCenter),
  TourStep(id: 'files_tab', tabIndex: 1, icon: 'folder', anchor: TourAnchor.middle, pointer: TourPointer.downTab),
  TourStep(id: 'media_tab', tabIndex: 2, icon: 'photoCat', anchor: TourAnchor.middle, pointer: TourPointer.downTab),
  TourStep(id: 'protect_tab', tabIndex: 3, icon: 'shield', anchor: TourAnchor.middle, pointer: TourPointer.downTab),
  TourStep(id: 'tools_header', tabIndex: 0, icon: 'tasks', anchor: TourAnchor.bottom, pointer: TourPointer.upRight),
];

/// Interactive walkthrough overlay rendered inside [GlassShell].
/// Switches real tabs as the user advances (letting the dock's own active pill highlight the section)
/// and uses a high-contrast frosted obsidian card so text stays crisp over any screen underneath.
class BotTourOverlay extends StatefulWidget {
  const BotTourOverlay({
    super.key,
    required this.wide,
    required this.tabCount,
    required this.onSelectTab,
    required this.onFinish,
    this.narrator = const SilentTourNarrator(),
  });

  final bool wide;
  final int tabCount;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onFinish;
  final TourVoiceNarrator narrator;

  @override
  State<BotTourOverlay> createState() => _BotTourOverlayState();
}

class _BotTourOverlayState extends State<BotTourOverlay> with SingleTickerProviderStateMixin {
  int _index = 0;
  late final AnimationController _enterCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  )..forward();

  TourStep get _step => paranoicTourSteps[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activateStep(0, initial: true);
    });
  }

  @override
  void dispose() {
    unawaited(widget.narrator.stop());
    _enterCtrl.dispose();
    super.dispose();
  }

  void _activateStep(int next, {bool initial = false}) {
    unawaited(widget.narrator.stop());
    final step = paranoicTourSteps[next];
    widget.onSelectTab(step.tabIndex);
    setState(() => _index = next);
    if (!initial) {
      Haptics.tap();
      _enterCtrl.forward(from: 0.35);
    }
    unawaited(widget.narrator.speak(step));
  }

  void _next() {
    if (_index + 1 < paranoicTourSteps.length) {
      _activateStep(_index + 1);
    } else {
      _complete();
    }
  }

  void _prev() {
    if (_index > 0) _activateStep(_index - 1);
  }

  void _complete() {
    unawaited(widget.narrator.stop());
    Haptics.success();
    widget.onFinish();
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final pad = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final isLast = _index == paranoicTourSteps.length - 1;
    final bottomNavHeight = widget.wide ? 28.0 : (pad.bottom + 88.0);
    final double cardBottom = switch (step.anchor) {
      TourAnchor.bottom => bottomNavHeight + 12,
      TourAnchor.middle => math.max(bottomNavHeight + 24, size.height * 0.18),
      TourAnchor.top => math.max(bottomNavHeight + 40, size.height * 0.42),
    };

    final surfaceBase = appTheme.value.ground.first;

    return Positioned.fill(
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut),
        child: Stack(
          children: [
            // Soft spotlight veil dims the background without obstructing the active dock tab.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _next,
              child: Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: switch (step.pointer) {
                      TourPointer.upCenter => const Alignment(0, -0.58),
                      TourPointer.upRight => const Alignment(0.75, -0.82),
                      TourPointer.downTab => const Alignment(0, 0.90),
                      TourPointer.none => Alignment.center,
                    },
                    radius: 0.85,
                    colors: [
                      Colors.black.withValues(alpha: .22),
                      Colors.black.withValues(alpha: .64),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: cardBottom,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: UiPrefs.solid.value ? 0 : 18,
                        sigmaY: UiPrefs.solid.value ? 0 : 18,
                      ),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          color: surfaceBase.withValues(alpha: .94),
                          border: Border.all(color: Palette.accent.withValues(alpha: .32), width: 1.1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .52),
                              blurRadius: 32,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(13),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Palette.accent.withValues(alpha: .22),
                                        appTheme.value.accentDeep.withValues(alpha: .10),
                                      ],
                                    ),
                                    border: Border.all(color: Palette.accent.withValues(alpha: .38)),
                                  ),
                                  child: Center(child: RefIcon(step.icon, size: step.icon == 'logo' ? 28 : 21, color: Palette.text)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${step.badge} · ${_index + 1}/${paranoicTourSteps.length}',
                                        style: ts(11, weight: FontWeight.w600, color: Palette.accent),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(step.title, style: ts(16, weight: FontWeight.w700)),
                                    ],
                                  ),
                                ),
                                Pressable(
                                  onTap: _complete,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    child: Text(t.commonSkip, style: ts(12, color: Palette.faint)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: Align(
                                key: ValueKey(step.id),
                                alignment: Alignment.centerLeft,
                                child: Text(step.speech, style: ts(13.5, color: Palette.text.withValues(alpha: .94), height: 20)),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                for (var i = 0; i < paranoicTourSteps.length; i++)
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    margin: const EdgeInsets.only(right: 5),
                                    width: i == _index ? 18 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      color: i == _index
                                          ? Palette.accent
                                          : Palette.text.withValues(alpha: i < _index ? .38 : .18),
                                    ),
                                  ),
                                const Spacer(),
                                if (_index > 0) ...[
                                  Pressable(
                                    onTap: _prev,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        color: Palette.text.withValues(alpha: .08),
                                        border: Border.all(color: Palette.text.withValues(alpha: .16)),
                                      ),
                                      child: RefIcon('back', size: 15, color: Palette.text),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Pressable(
                                  onTap: _next,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      gradient: Palette.accentFill,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          isLast ? t.commonDone : t.commonNext,
                                          style: ts(13, weight: FontWeight.w700, color: Palette.ink),
                                        ),
                                        const SizedBox(width: 5),
                                        RefIcon(isLast ? 'check' : 'next', size: 14, color: Palette.ink),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
