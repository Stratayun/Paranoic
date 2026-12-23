import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The ground of the system splash (styles.xml): the app's first picture continues it.
const splashGround = Color(0xFF161413);

/// One look of the app: ink colours, the accent and the lights that drift behind the glass.
class AppTheme {
  const AppTheme({required this.id, required this.name, required this.text, required this.muted, required this.accent,
    required this.accentDeep, required this.ink, required this.green, required this.blue, required this.sand, required this.red,
    required this.ground, required this.lights, this.lightStrength = .55});

  final String id;
  final String name;
  final Color text;
  final Color muted;
  /// The bright accent and its deeper end: active navigation, selected chips, the Create button.
  final Color accent;
  final Color accentDeep;
  /// Text and icons on the accent.
  final Color ink;
  final Color green, blue, sand, red;
  /// The backdrop's base gradient, top left to bottom right.
  final List<Color> ground;
  /// The drifting lights behind the glass.
  final List<Color> lights;
  final double lightStrength;
}

/// Warm smoked glass over a deep graphite ground, the tones of the logo.
const glassTheme = AppTheme(id: 'glass', name: 'Glass',
  text: Color(0xFFFFFAF1), muted: Color(0xFFE0D9CE), accent: Color(0xFFFFF9E8), accentDeep: Color(0xFFE2D7C1), ink: Color(0xFF302D29),
  green: Color(0xFFC7DABD), blue: Color(0xFFD0DCE1), sand: Color(0xFFF0D7AD), red: Color(0xFFFFB4A8),
  ground: [Color(0xFF1D1A19), Color(0xFF131211), Color(0xFF1A1817)],
  lights: [Color(0xFFB9A48A), Color(0xFF7F8C86), Color(0xFF8C7663), Color(0xFF6E7488), Color(0xFFA88F78)], lightStrength: .3);

/// Deep blue glass, the v3.2.5 Deep Ocean palette.
const oceanTheme = AppTheme(id: 'ocean', name: 'Deep Ocean',
  text: Color(0xFFE1EDF0), muted: Color(0xFFB2C4CD), accent: Color(0xFFE4F4F8), accentDeep: Color(0xFFA4CDD7), ink: Color(0xFF0E2430),
  green: Color(0xFFA2CBB8), blue: Color(0xFFA6CDE0), sand: Color(0xFFD3BC98), red: Color(0xFFE7A5A5),
  ground: [Color(0xFF0D1A22), Color(0xFF09131A), Color(0xFF0E1D26)],
  lights: [Color(0xFF2F7A8C), Color(0xFF2A4C7A), Color(0xFF3E8F9E), Color(0xFF34407A), Color(0xFF1F6A7E)], lightStrength: .62);

/// True black for OLED screens, with only a faint cool light behind the glass.
const amoledTheme = AppTheme(id: 'amoled', name: 'AMOLED',
  text: Color(0xFFF1F1F1), muted: Color(0xFFB2B2B2), accent: Color(0xFFF4F7F8), accentDeep: Color(0xFFC6D1D6), ink: Color(0xFF0A0A0A),
  green: Color(0xFFA5C5AE), blue: Color(0xFFA4C3D6), sand: Color(0xFFD7BB94), red: Color(0xFFECA3A3),
  ground: [Color(0xFF000000), Color(0xFF000000), Color(0xFF000000)],
  lights: [Color(0xFF2A2F33), Color(0xFF1C2226), Color(0xFF24282B), Color(0xFF181C1F), Color(0xFF202427)], lightStrength: .5);

/// Deep nocturnal pine & emerald glass.
const forestTheme = AppTheme(id: 'forest', name: 'Nordic Pine',
  text: Color(0xFFEAF3EE), muted: Color(0xFFB8CBC0), accent: Color(0xFFDFF4E5), accentDeep: Color(0xFF9AC9AA), ink: Color(0xFF0E2118),
  green: Color(0xFFA8D9B5), blue: Color(0xFFA5D2D8), sand: Color(0xFFE2CCA1), red: Color(0xFFECA8A2),
  ground: [Color(0xFF101D18), Color(0xFF0A1410), Color(0xFF12211B)],
  lights: [Color(0xFF2D6B52), Color(0xFF3E6F5E), Color(0xFF5A7A4C), Color(0xFF254C42), Color(0xFF396D56)], lightStrength: .58);

/// Moody obsidian-amethyst glass.
const violetTheme = AppTheme(id: 'violet', name: 'Midnight Plum',
  text: Color(0xFFF0ECF7), muted: Color(0xFFC3BBD1), accent: Color(0xFFEEE8FA), accentDeep: Color(0xFFC4B3E6), ink: Color(0xFF1A122B),
  green: Color(0xFFB2D6BE), blue: Color(0xFFB5CCE8), sand: Color(0xFFE6CFA8), red: Color(0xFFF2AAB2),
  ground: [Color(0xFF191426), Color(0xFF110E1B), Color(0xFF1D162C)],
  lights: [Color(0xFF6B4C9A), Color(0xFF42528C), Color(0xFF84558E), Color(0xFF3D3670), Color(0xFF5D468A)], lightStrength: .60);

/// Warm dark obsidian with subtle terracotta & copper glow.
const emberTheme = AppTheme(id: 'ember', name: 'Copper Dusk',
  text: Color(0xFFFAF0EA), muted: Color(0xFFD6C0B4), accent: Color(0xFFFFEFE2), accentDeep: Color(0xFFE2BA9E), ink: Color(0xFF2A1712),
  green: Color(0xFFBDD4B3), blue: Color(0xFFC4D3DE), sand: Color(0xFFF2CFA1), red: Color(0xFFFFAEA2),
  ground: [Color(0xFF211613), Color(0xFF160F0D), Color(0xFF261814)],
  lights: [Color(0xFFA65E46), Color(0xFF8C4A3E), Color(0xFFB07A4E), Color(0xFF6E3D3B), Color(0xFF9E6248)], lightStrength: .56);

const appThemes = [glassTheme, oceanTheme, amoledTheme, forestTheme, violetTheme, emberTheme];

/// The current look; the app rebuilds when it changes.
final appTheme = ValueNotifier<AppTheme>(glassTheme);

/// Colours of the current theme.
class Palette {
  static AppTheme get _t => appTheme.value;
  static Color get text => _t.text;
  static Color get muted => _t.muted;
  static Color get faint => _t.text.withValues(alpha: .78);
  static Color get accent => _t.accent;
  static Color get ink => _t.ink;
  static Color get green => _t.green;
  static Color get blue => _t.blue;
  static Color get sand => _t.sand;
  static Color get red => _t.red;
  static Color get background => _t.ground.first;
  /// The accent as a fill: active navigation, selected chips, the Create button.
  static LinearGradient get accentFill => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_t.accent, _t.accentDeep]);
  /// A soft accent wash for selected rows and tiles.
  static Color get accentWash => _t.accent.withValues(alpha: .22);
  /// Opaque surfaces for the solid look: a panel and a tile resting on it.
  static Color surface(int depth) => Color.lerp(_t.ground.first, _t.text, depth == 0 ? .07 : .12)!;
}

/// CSS timing functions of the reference.
class Ease {
  static const page = Cubic(0.22, 0.7, 0.25, 1);
  static const photo = Cubic(0.22, 0.72, 0.18, 1);
  static const fill = Cubic(0.15, 0.83, 0.25, 1);
  static const out = Cubic(0, 0, 0.58, 1);
  static const standard = Cubic(0.25, 0.1, 0.25, 1);
}

const fontFamily = 'Inter';

TextStyle ts(double size, {double? height, FontWeight weight = FontWeight.w400, Color? color}) =>
    TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      height: height == null ? null : (height <= 4.0 ? height : height / size),
      fontWeight: weight,
      color: color ?? Palette.text,
    );

/// Appearance preferences the Settings screen changes live.
class UiPrefs {
  /// Multiplies the glass blur: 0 is clear glass, 1 the reference, 1.6 frosted.
  static final blur = ValueNotifier<double>(1);
  /// Text size, 0.9 to 1.2.
  static final textScale = ValueNotifier<double>(1);
  static final motion = ValueNotifier<bool>(true);
  /// Solid surfaces instead of glass: opaque panels on a plain ground, no blur and no drifting light.
  static final solid = ValueNotifier<bool>(false);
}
