import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/home/storage_pile.dart';
import 'package:paranoic/features/protection/app_lock.dart' show appLocked;
import 'package:paranoic/shell/home_logo.dart' show firstScreenShown;

/// Incremented whenever the user deletes files or empties Trash: the pile on Home shows it the next time it is seen.
final ValueNotifier<int> storageBurnRequests = ValueNotifier<int>(0);

/// Asks the storage gauge on Home to show that something was cleaned.
void triggerStorageBurn() => storageBurnRequests.value++;

/// One category of the storage gauge.
@immutable
class TankSlice {
  const TankSlice({required this.id, required this.title, required this.color, required this.gb});

  /// Id of the [UsageShare]: chooses the picture on the files.
  final String id;
  final String title;
  final Color color;
  final double gb;

  @override
  bool operator ==(Object other) =>
      other is TankSlice && other.id == id && other.title == title && other.color == color && other.gb == gb;
  @override
  int get hashCode => Object.hash(id, title, color, gb);
}

/// The categories that take any space at all.
List<TankSlice> buildTankSlices(List<UsageShare> shares) => [
      for (final s in shares)
        if (s.gb > 0.001) TankSlice(id: s.id, title: s.title, color: Color(s.color), gb: s.gb),
    ];

/// The storage gauge of Home: files that fall into a pile, as many and as large as the memory they stand for.
/// They fall at every visit, scatter under a finger, line up when their category is chosen and break into splinters
/// when something is deleted. A pile at rest draws nothing.
class StorageTankGauge extends StatefulWidget {
  const StorageTankGauge({
    super.key,
    required this.slices,
    required this.totalGb,
    this.selected = -1,
    this.active = true,
    this.onPick,
    this.title,
    this.button,
  });

  final List<TankSlice> slices;
  final double totalGb;
  final int selected;

  /// Home is the open tab.
  final bool active;

  /// A file of this category was tapped.
  final ValueChanged<int>? onPick;

  /// What lies over the gauge and must stay readable: files bounce off it.
  final GlobalKey? title, button;

  @override
  State<StorageTankGauge> createState() => StorageTankGaugeState();
}

class StorageTankGaugeState extends State<StorageTankGauge> with SingleTickerProviderStateMixin {
  @visibleForTesting
  final pile = StoragePile();
  late final Ticker _ticker = createTicker(_onTick);
  late final AppLifecycleListener _app;
  Duration _last = Duration.zero;
  int _burns = storageBurnRequests.value;
  bool _seen = false, _dropNext = false;

  /// Seconds until the pile is compared with the numbers after a cleaning; null when there was none.
  double? _compareIn;
  Offset? _down;

  bool get _motion => UiPrefs.motion.value && Prefs.get<bool>('home.storageMotion');
  bool get _runs => _seen && _motion;

  @override
  void initState() {
    super.initState();
    pile
      ..slices = widget.slices
      ..totalGb = widget.totalGb
      ..selected = widget.selected;
    storageBurnRequests.addListener(_onBurn);
    UiPrefs.motion.addListener(_onMotion);
    Prefs.values.addListener(_onMotion);
    firstScreenShown.addListener(_look);
    appLocked.addListener(_look);
    _app = AppLifecycleListener(onHide: () => _look(hidden: true), onShow: _look);
    _look();
  }

  @override
  void didUpdateWidget(covariant StorageTankGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _look();
    if (!listEquals(oldWidget.slices, widget.slices) || oldWidget.totalGb != widget.totalGb) _take();
    if (pile.selected != widget.selected) {
      pile.select(widget.selected, jump: !_ticker.isActive && !_runs);
      _run();
    }
  }

  @override
  void dispose() {
    storageBurnRequests.removeListener(_onBurn);
    UiPrefs.motion.removeListener(_onMotion);
    Prefs.values.removeListener(_onMotion);
    firstScreenShown.removeListener(_look);
    appLocked.removeListener(_look);
    _app.dispose();
    _ticker.dispose();
    pile.dispose();
    super.dispose();
  }

  void _look({bool hidden = false}) {
    final seen = !hidden && widget.active && firstScreenShown.value && !appLocked.value;
    if (seen == _seen) return;
    _seen = seen;
    if (!seen) {
      _stop();
    } else if (_motion) {
      // After a cleaning the old pile falls first, so that the owner sees what left it.
      if (_burns != storageBurnRequests.value && _sameKinds) {
        _compareIn = 2;
      } else {
        _compareIn = null;
        _accept();
      }
      _burns = storageBurnRequests.value;
      _drop();
    } else {
      _burns = storageBurnRequests.value;
    }
  }

  bool get _sameKinds =>
      pile.slices.isNotEmpty && listEquals([for (final s in pile.slices) s.id], [for (final s in widget.slices) s.id]);

  void _accept() => pile
    ..slices = widget.slices
    ..totalGb = widget.totalGb;

  /// New numbers from the core.
  void _take() {
    if (!_motion) {
      _accept();
      pile.pack();
    } else if (_seen && _compareIn == null) {
      if (_dropNext || !_sameKinds) {
        _accept();
        _drop();
      } else {
        pile.sync(widget.slices, widget.totalGb);
        _run();
      }
    }
  }

  void _onBurn() {
    if (!_runs) return;
    _burns = storageBurnRequests.value;
    // The new numbers arrive a moment after the deletion itself.
    _compareIn ??= .6;
    _run();
  }

  void _onMotion() {
    if (_motion) return;
    _stop();
    _compareIn = null;
    _dropNext = false;
    _accept();
    pile.pack();
  }

  /// The files fall from the next frame on: the places of the numbers and the button are known only after layout.
  void _drop() {
    pile.clear();
    _dropNext = true;
    _run();
  }

  void _run() {
    if (_runs && !_ticker.isActive) {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _stop() {
    if (_ticker.isActive) _ticker.stop();
    pile.finger = null;
    _down = null;
  }

  Rect? _place(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject(), own = context.findRenderObject();
    if (box is! RenderBox || own is! RenderBox || !box.hasSize || !own.hasSize) return null;
    return own.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (_dropNext) {
      _dropNext = false;
      pile.drop(title: _place(widget.title), button: _place(widget.button));
      return;
    }
    if (_compareIn case final left?) {
      _compareIn = left - dt;
      if (left <= dt) {
        _compareIn = null;
        if (!_sameKinds) {
          _accept();
          return _drop();
        }
        if (!pile.sync(widget.slices, widget.totalGb)) pile.hop();
      }
    }
    pile.tick(dt);
    if (pile.calm && _compareIn == null) _ticker.stop();
  }

  void _resize(Size size) {
    if (size == pile.size) return;
    pile
      ..size = size
      ..clear()
      ..forgetPictures();
    if (_runs) {
      _drop();
    } else {
      pile.pack();
    }
  }

  void _pointer(PointerEvent e) {
    if (!_runs || _dropNext) return;
    final from = _down;
    if (from == null || (pile.finger == null && (e.localPosition - from).distance < 8)) return;
    pile
      ..fingerSpeed = pile.finger == null ? Offset.zero : e.localDelta * 90
      ..finger = e.localPosition;
    _run();
  }

  void _lift(PointerEvent e) {
    _down = null;
    pile.finger = null;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: LayoutBuilder(builder: (context, box) {
            _resize(box.biggest);
            return Listener(
              onPointerDown: (e) => _down = e.localPosition,
              onPointerMove: _pointer,
              onPointerUp: _lift,
              onPointerCancel: _lift,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final slice = pile.sliceAt(d.localPosition);
                  if (slice >= 0) widget.onPick?.call(slice);
                },
                child: CustomPaint(painter: _GaugePainter(pile, Palette.text, Palette.background, UiPrefs.solid.value), size: Size.infinite),
              ),
            );
          }),
        ),
      );
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.pile, this.text, this.ground, this.solid) : super(repaint: pile);
  final StoragePile pile;
  final Color text, ground;
  final bool solid;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final all = Offset.zero & size;
    final sheen = Rect.fromLTWH(0, 0, size.width, size.height * .42);
    canvas
      ..drawRect(all, Paint()..color = solid ? text.withValues(alpha: .04) : Colors.black.withValues(alpha: .24))
      ..drawRect(
          sheen,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [text.withValues(alpha: .07), Colors.transparent],
            ).createShader(sheen));
    pile.paint(canvas, ground: ground);
    canvas.drawRRect(
      RRect.fromRectAndRadius(all.deflate(.5), const Radius.circular(15.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = text.withValues(alpha: .12),
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.pile != pile || old.text != text || old.ground != ground || old.solid != solid;
}
