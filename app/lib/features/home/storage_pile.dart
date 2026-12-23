import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:forge2d/forge2d.dart' as b2;
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/home/storage_meter.dart' show TankSlice;

/// Pixels in one metre of the physical world.
const _ppm = 20.0;

/// One file of the pile. It stands for a part of its category, not for a real file.
class PileFile {
  PileFile(this.slice, this.weight, this.size);

  /// Index of the category in [StoragePile.slices].
  final int slice;

  /// 1, 2 or 4 shares of the memory: the area of the file is its weight.
  final int weight;
  final Size size;
  Offset at = Offset.zero;
  double angle = 0;
  b2.Body? _body;
  Offset _row = Offset.zero;
  double _rowScale = 1;
  double _lift = 0;
  double? _bursts;

  bool get lined => _body == null;
}

/// A splinter of a deleted file.
class _Splinter {
  _Splinter(this.at, this.speed, this.angle, this.spin, this.size, this.color, this.born);
  Offset at, speed;
  double angle;
  final double spin, size, born;
  final Color color;
}

/// The pile of files itself: what lies in it, how it falls and when it has come to rest. Knows nothing about widgets.
class StoragePile extends ChangeNotifier {
  StoragePile([math.Random? random]) : _random = random ?? math.Random();
  final math.Random _random;

  static const _splinterLife = .95;

  List<TankSlice> slices = const [];
  double totalGb = 0;
  Size size = Size.zero;
  final files = <PileFile>[];
  int selected = -1;

  /// The finger that stirs the pile, and its speed in pixels per second.
  Offset? finger;
  Offset fingerSpeed = Offset.zero;

  final _queue = <(double, PileFile)>[];
  final _splinters = <_Splinter>[];
  final _pictures = <(String, int, int), ui.Picture>{};
  b2.World _world = b2.World(b2.Vector2(0, 50));
  double _now = 0, _left = 0;
  bool _moving = false;

  /// When the pile was last disturbed. Two seconds later slow creeping is braked, four seconds
  /// later the pile falls asleep whatever happens: it must not draw for ever.
  double _stirred = 0;

  /// Shares the whole memory is cut into: more on a wide card, so that the files stay the size of files.
  int get _shares => (128 * size.width / 337).round().clamp(96, 220);
  double _units(double gb) => totalGb <= 0 ? 0 : gb / totalGb * _shares;

  /// Nothing moves: the gauge may stop drawing.
  bool get calm =>
      _queue.isEmpty &&
      _splinters.isEmpty &&
      finger == null &&
      !_moving &&
      files.every((f) => f._bursts == null && !(f._body?.isAwake ?? false));

  static List<int> _split(int units) {
    final big = (units * .5) ~/ 4, middle = ((units - big * 4) * .62) ~/ 2;
    return [
      for (var i = 0; i < big; i++) 4,
      for (var i = 0; i < middle; i++) 2,
      for (var i = big * 4 + middle * 2; i < units; i++) 1,
    ];
  }

  PileFile _file(int slice, int weight) {
    final area = weight * size.width * math.max(40, size.height - 56) * .62 / _shares;
    final w = math.sqrt(area / 1.24);
    return PileFile(slice, weight, Size(w, w * 1.24));
  }

  List<PileFile> _all() => [
        for (final (i, s) in slices.indexed)
          for (final weight in _split(math.max(1, _units(s.gb).round()))) _file(i, weight),
      ];

  void clear() {
    files.clear();
    _queue.clear();
    _splinters.clear();
    _world = b2.World(b2.Vector2(0, 50));
    _moving = false;
    _left = 0;
  }

  /// Lays the files out in even rows at once, for when motion is off.
  void pack() {
    clear();
    if (size.width < 40) return;
    final all = _all()..sort((a, b) => b.weight != a.weight ? b.weight - a.weight : a.slice - b.slice);
    var x = 4.0, floor = size.height - 3;
    double? high;
    for (final f in all) {
      if (x + f.size.width > size.width - 4) {
        floor -= high! + 1.5;
        x = 4;
        high = null;
      }
      high ??= f.size.height;
      f.at = Offset(x + f.size.width / 2, floor - f.size.height / 2);
      x += f.size.width + 1.5;
      files.add(f);
    }
    if (selected >= 0) _line(jump: true);
    notifyListeners();
  }

  /// Empties the gauge and lets the files fall. They bounce off [title] (the numbers) and [button].
  void drop({Rect? title, Rect? button}) {
    clear();
    if (size.width < 40) return;
    _buildWalls(title, button);
    final all = [for (final f in _all()) (f.weight + _random.nextDouble() * 3.5, f)]..sort((a, b) => b.$1.compareTo(a.$1));
    for (final (k, (_, f)) in all.indexed) {
      _queue.add((_now + k * 1.25 / all.length, f));
    }
    notifyListeners();
  }

  void _buildWalls(Rect? title, Rect? button) {
    final w = size.width, h = size.height;
    void solid(List<Offset> points, {double friction = .05}) {
      final shape = b2.PolygonShape()..set([for (final p in points) b2.Vector2(p.dx / _ppm, p.dy / _ppm)]);
      _world.createBody(b2.BodyDef()).createFixture(b2.FixtureDef(shape, friction: friction, restitution: .25));
    }

    void box(double l, double t, double r, double b) => solid([Offset(l, t), Offset(r, t), Offset(r, b), Offset(l, b)]);
    box(-60, h - 2, w + 60, h + 60);
    box(-60, -600, 2, h + 60);
    box(w - 2, -600, w + 60, h + 60);
    // Steep and slippery roofs: nothing may stay on them.
    if (title != null) {
      final right = math.min(title.right + 4, w * .42);
      solid([
        const Offset(-4, -70), Offset(right - 6, title.top + 2), Offset(right + 6, title.top + 14),
        Offset(right, title.bottom + 1), Offset(-4, title.bottom + 1), //
      ], friction: 0);
    }
    if (button != null) {
      final left = math.max(button.left - 3, w * .5);
      solid([
        Offset(w + 4, -60), Offset(w + 4, button.bottom + 2),
        Offset(left, button.bottom + 2), Offset(left - 3, button.top + 3), //
      ], friction: 0);
    }
  }

  void _embody(PileFile f, {Offset speed = Offset.zero, double spin = 0}) {
    _stirred = _now;
    final body = _world.createBody(b2.BodyDef(
      type: b2.BodyType.dynamic,
      position: b2.Vector2(f.at.dx / _ppm, f.at.dy / _ppm),
      angle: f.angle,
      linearVelocity: b2.Vector2(speed.dx / _ppm, speed.dy / _ppm),
      angularVelocity: spin,
      linearDamping: .35,
      angularDamping: .6,
    ));
    final shape = b2.PolygonShape()..setAsBoxXY(f.size.width / 2 / _ppm, f.size.height / 2 / _ppm);
    body.createFixture(b2.FixtureDef(shape, density: 1, friction: .12, restitution: .22));
    f._body = body;
  }

  void _spawn(PileFile f) {
    final w = size.width;
    f
      ..at = Offset(w * (.3 + .46 * _random.nextDouble()), -26 - _random.nextDouble() * 26)
      ..angle = (_random.nextDouble() - .5) * .9;
    files.add(f);
    if (f.slice == selected) {
      _line();
    } else {
      _embody(f, speed: Offset((_random.nextDouble() - .5) * 95, 60), spin: (_random.nextDouble() - .5) * 4);
    }
  }

  /// Brings the pile to the new numbers: what became smaller loses files, what grew gets new ones from above.
  /// Returns true when something was taken away.
  bool sync(List<TankSlice> to, double total) {
    slices = to;
    totalGb = total;
    var taken = false, order = 0;
    for (final (i, s) in to.indexed) {
      final here = [
        for (final f in files) if (f.slice == i && f._bursts == null) f,
        for (final (_, f) in _queue) if (f.slice == i) f,
      ]..sort((a, b) => b.weight - a.weight);
      var more = math.max(1, _units(s.gb).round()) - here.fold<int>(0, (sum, f) => sum + f.weight);
      for (final f in here) {
        if (more >= 0) break;
        if (f.weight > -more) continue;
        more += f.weight;
        if (files.contains(f)) {
          f._bursts = _now + .07 * order++;
          taken = true;
        } else {
          _queue.removeWhere((q) => identical(q.$2, f));
        }
      }
      for (final weight in _split(math.max(0, more))) {
        _queue.add((_now + .06 * order++, _file(i, weight)));
      }
    }
    _queue.sort((a, b) => a.$1.compareTo(b.$1));
    notifyListeners();
    return taken;
  }

  /// The pile shrugs: something was cleaned, but less than one file of the gauge.
  void hop() {
    _stirred = _now;
    for (final f in files) {
      f._body?.linearVelocity = b2.Vector2((_random.nextDouble() - .5) * 3, -5 - _random.nextDouble() * 5);
    }
    notifyListeners();
  }

  /// Lines the files of category [index] up in a row above the pile; -1 lets them fall back.
  void select(int index, {bool jump = false}) {
    selected = index;
    if (jump) return pack();
    for (final f in files) {
      if (f.slice != index && f.lined) _embody(f, spin: (_random.nextDouble() - .5) * 2);
    }
    _line();
    _wake();
    notifyListeners();
  }

  void _line({bool jump = false}) {
    if (selected < 0) return;
    const gap = 4.0;
    final row = [for (final f in files) if (f.slice == selected) f]..sort((a, b) => b.weight - a.weight);
    final width = row.fold(-gap, (sum, f) => sum + f.size.width + gap);
    final scale = math.min(1.0, (size.width - 24) / math.max(1, width));
    var x = (size.width - width * scale) / 2;
    for (final f in row) {
      if (f._body case final body?) {
        _world.destroyBody(body);
        f._body = null;
      }
      f
        .._row = Offset(x + f.size.width * scale / 2, size.height * .62)
        .._rowScale = scale;
      x += (f.size.width + gap) * scale;
      if (jump) {
        f
          ..at = f._row
          ..angle = 0
          .._lift = 1;
      }
    }
    _moving = !jump;
  }

  void _wake() {
    _stirred = _now;
    for (final f in files) {
      f._body?.setAwake(true);
    }
  }

  /// The category of the file under [point], or -1.
  int sliceAt(Offset point) {
    var best = -1;
    var near = 22.0;
    for (final f in files) {
      final d = (f.at - point).distance - (f.slice == selected ? 6 : 0);
      if (d < near) {
        near = d;
        best = f.slice;
      }
    }
    return best;
  }

  void tick(double seconds) {
    _left += math.min(seconds, .05);
    while (_left >= 1 / 120) {
      _left -= 1 / 120;
      _step(1 / 120);
    }
    notifyListeners();
  }

  void _step(double dt) {
    _now += dt;
    while (_queue.isNotEmpty && _queue.first.$1 <= _now) {
      _spawn(_queue.removeAt(0).$2);
    }
    final gone = [for (final f in files) if (f._bursts case final at? when at <= _now) f];
    if (gone.isNotEmpty) {
      gone.forEach(_burst);
      _line();
      _wake();
    }
    for (final f in files) {
      if (f._body case final body? when body.isAwake) _guide(f, body);
      if (f._body case final body? when finger != null) _stir(f, body, finger!);
    }
    _world.stepDt(dt);
    var moving = false;
    final ease = 1 - math.exp(-dt * 9);
    for (final f in files) {
      if (f._body case final body?) {
        f
          ..at = Offset(body.position.x * _ppm, body.position.y * _ppm)
          ..angle = body.angle;
      } else {
        final upright = (f.angle / (2 * math.pi)).round() * 2 * math.pi;
        f
          ..at = Offset.lerp(f.at, f._row, ease)!
          ..angle += (upright - f.angle) * ease;
        if ((f.at - f._row).distance > .2 || (f.angle - upright).abs() > .01) moving = true;
      }
      final lift = f.lined ? 1.0 : 0.0;
      f._lift += (lift - f._lift) * ease;
      if ((f._lift - lift).abs() > .01) {
        moving = true;
      } else {
        f._lift = lift;
      }
    }
    _moving = moving;
    for (final s in _splinters) {
      s
        ..speed += Offset(0, 230 * dt)
        ..at += s.speed * dt
        ..angle += s.spin * dt;
    }
    _splinters.removeWhere((s) => _now - s.born > _splinterLife);
  }

  /// Keeps a flying file upright, not too fast and never outside.
  void _guide(PileFile f, b2.Body body) {
    final v = body.linearVelocity, p = body.position, speed = v.length;
    if (_now - _stirred > 4 && speed < 4) return body.setAwake(false);
    if (speed > 33) body.linearVelocity = v.scaled(33 / speed);
    if (_now - _stirred > 2 && speed < 2) {
      body
        ..linearVelocity = v.scaled(.9)
        ..angularVelocity = body.angularVelocity * .9;
    }
    if (speed > 3.6) body.angularVelocity -= math.sin(body.angle) * .3;
    final x = p.x * _ppm, y = p.y * _ppm;
    if (y > size.height + 20 || x < -10 || x > size.width + 10) {
      body.setTransform(b2.Vector2(size.width / 2 / _ppm, -1), 0);
    } else if (y < f.size.height * .6 && speed < 2) {
      // Hanging over the edge: roll towards the middle.
      body.linearVelocity = b2.Vector2(x < size.width / 2 ? 5 : -5, 3.5);
    }
  }

  void _stir(PileFile f, b2.Body body, Offset finger) {
    final away = f.at - finger, d = math.max(1.0, away.distance);
    if (d >= 34) return;
    _stirred = _now;
    final v = body.linearVelocity, push = (34 - d) * 4.2 / _ppm / d;
    body
      ..setAwake(true)
      ..linearVelocity = b2.Vector2(
        v.x * .8 + away.dx * push + fingerSpeed.dx.clamp(-800, 800) * .12 / _ppm,
        v.y * .8 + away.dy * push * .7 - 1.4,
      );
  }

  void _burst(PileFile f) {
    if (f._body case final body?) _world.destroyBody(body);
    files.remove(f);
    final color = f.slice < slices.length ? slices[f.slice].color : const Color(0xFFE9E2D6);
    for (var k = 0; k < 7; k++) {
      final a = k / 7 * 2 * math.pi + _random.nextDouble(), way = Offset(math.cos(a), math.sin(a));
      _splinters.add(_Splinter(
        f.at + way * f.size.width * .25,
        Offset(way.dx * (50 + _random.nextDouble() * 60), way.dy * 50 - 70 - _random.nextDouble() * 60),
        a, (_random.nextDouble() - .5) * 14, f.size.width * (.2 + _random.nextDouble() * .16),
        _shade(color, (k % 3 - 1) * .3), _now, //
      ));
    }
  }

  void paint(Canvas canvas, {required Color ground}) {
    void draw(PileFile f) {
      if (f.slice >= slices.length) return;
      final s = slices[f.slice];
      final picture = _pictures.putIfAbsent((s.id, f.weight, s.color.toARGB32()), () => _record(s, f.size));
      final scale = 1 + (f._rowScale - 1) * f._lift;
      canvas
        ..save()
        ..translate(f.at.dx, f.at.dy)
        ..rotate(f.angle)
        ..scale(scale);
      if (f._lift > .02) {
        canvas.drawRect((Offset(1 - f.size.width / 2, 3 - f.size.height / 2)) & f.size,
            Paint()..color = Colors.black.withValues(alpha: .3 * f._lift));
      }
      canvas
        ..drawPicture(picture)
        ..restore();
    }

    var lifted = 0.0;
    for (final f in files) {
      lifted = math.max(lifted, f._lift);
      if (f._lift == 0) draw(f);
    }
    if (lifted > 0) {
      canvas.drawRect(Offset.zero & size, Paint()..color = ground.withValues(alpha: .7 * lifted));
      for (final f in files) {
        if (f._lift > 0) draw(f);
      }
    }
    for (final s in _splinters) {
      final age = (_now - s.born) / _splinterLife, r = s.size;
      canvas
        ..save()
        ..translate(s.at.dx, s.at.dy)
        ..rotate(s.angle)
        ..drawPath(
            Path()..addPolygon([Offset(0, -r), Offset(r * .87, r * .5), Offset(-r * .87, r * .5)], true),
            Paint()..color = s.color.withValues(alpha: (1 - age * age).clamp(0, 1)))
        ..restore();
    }
  }

  static ui.Picture _record(TankSlice slice, Size size) {
    final recorder = ui.PictureRecorder();
    _paintSheet(Canvas(recorder), slice.id, slice.color, size);
    return recorder.endRecording();
  }

  /// Forgets the drawn files: their size depends on the size of the gauge.
  void forgetPictures() {
    for (final p in _pictures.values) {
      p.dispose();
    }
    _pictures.clear();
  }

  @override
  void dispose() {
    forgetPictures();
    super.dispose();
  }
}

/// Lighter for a positive [by], darker for a negative one.
Color _shade(Color c, double by) => Color.lerp(c, by > 0 ? Colors.white : Colors.black, by.abs())!;

/// A sheet with a folded corner around the centre; what is on it tells the category.
void _paintSheet(Canvas canvas, String id, Color color, Size size) {
  final w = size.width, h = size.height, m = math.min(w, h);
  final l = -w / 2, t = -h / 2, r = w / 2, b = h / 2;
  final fold = math.min(math.min(w * .3, h * .24), 11.0), round = math.min(3.5, w * .16);
  final page = Path()
    ..moveTo(l + round, t)
    ..lineTo(r - fold, t)
    ..lineTo(r, t + fold)
    ..lineTo(r, b - round)
    ..quadraticBezierTo(r, b, r - round, b)
    ..lineTo(l + round, b)
    ..quadraticBezierTo(l, b, l, b - round)
    ..lineTo(l, t + round)
    ..quadraticBezierTo(l, t, l + round, t)
    ..close();
  canvas.drawPath(
      page,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: const Alignment(.4, 1),
          colors: [_shade(color, .42), _shade(color, -.22)],
        ).createShader(Rect.fromLTRB(l, t, r, b)));
  final ink = Paint()..color = _shade(color, -.72).withValues(alpha: .62);
  final line = Paint()
    ..color = ink.color
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.1, m * .045);
  canvas
    ..save()
    ..clipPath(page);
  switch (id) {
    case 'photo':
      canvas
        ..drawCircle(Offset(l + w * .32, t + h * .3), m * .12, Paint()..color = const Color(0xFFFFF3CF))
        ..drawPath(
            Path()
              ..addPolygon([Offset(l, b), Offset(l, b - h * .2), Offset(l + w * .36, b - h * .5), Offset(l + w * .8, b)], true),
            Paint()..color = _shade(color, -.42))
        ..drawPath(
            Path()
              ..addPolygon([Offset(l + w * .3, b), Offset(l + w * .7, b - h * .38), Offset(r, b - h * .12), Offset(r, b)], true),
            Paint()..color = _shade(color, -.62));
    case 'video':
      final side = math.max(2.0, w * .12), q = m * .2;
      final hole = Paint()..color = Colors.white.withValues(alpha: .6);
      canvas
        ..drawRect(Rect.fromLTWH(l, t, side, h), ink)
        ..drawRect(Rect.fromLTWH(r - side, t, side, h), ink);
      for (var k = 0; k < 4; k++) {
        final y = t + (k + .3) * h / 4;
        canvas
          ..drawRect(Rect.fromLTWH(l + side * .28, y, side * .44, h * .1), hole)
          ..drawRect(Rect.fromLTWH(r - side * .72, y, side * .44, h * .1), hole);
      }
      canvas.drawPath(Path()..addPolygon([Offset(-q * .7, -q), Offset(q, 0), Offset(-q * .7, q)], true),
          Paint()..color = Colors.white.withValues(alpha: .95));
    case 'audio':
      for (final (k, high) in const [.22, .5, .34, .62, .28].indexed) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset((k - 2) * w * .15, h * .05), width: w * .075, height: h * high),
                Radius.circular(w * .04)),
            ink);
      }
    case 'documents':
      for (var k = 0; k < 4; k++) {
        canvas.drawRect(
            Rect.fromLTWH(l + w * .18, t + h * (.32 + k * .15), w * (k == 3 ? .36 : .64), math.max(1.1, h * .045)), ink);
      }
    case 'archives':
      for (var k = 0; k < 6; k++) {
        canvas.drawRect(Rect.fromLTWH(k.isEven ? -w * .12 : 0, t + k * h * .1, w * .12, h * .1), ink);
      }
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, h * .22), width: w * .26, height: h * .2),
              Radius.circular(w * .06)),
          ink);
    case 'apps':
      for (final (x, y) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(x * m * .16, y * m * .16 + h * .04), width: m * .24, height: m * .24),
                Radius.circular(m * .06)),
            ink);
      }
    case 'system' || 'systemAndAppData':
      final q = m * .2;
      canvas
        ..drawRect(Rect.fromCircle(center: Offset.zero, radius: q), line)
        ..drawRect(Rect.fromCircle(center: Offset.zero, radius: q * .4), ink);
      for (final k in const [-.5, .5]) {
        for (final z in const [-1.0, 1.0]) {
          canvas
            ..drawLine(Offset(q * k, z * q), Offset(q * k, z * q * 1.45), line)
            ..drawLine(Offset(z * q, q * k), Offset(z * q * 1.45, q * k), line);
        }
      }
    default:
      for (var k = -1; k <= 1; k++) {
        canvas.drawCircle(Offset(k * m * .22, m * .04), m * .075, ink);
      }
  }
  canvas
    ..restore()
    ..drawPath(Path()..addPolygon([Offset(r - fold, t), Offset(r, t + fold), Offset(r - fold, t + fold)], true),
        Paint()..color = Palette.text.withValues(alpha: .75))
    ..drawPath(
        page,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6
          ..color = Palette.text.withValues(alpha: .28));
}
