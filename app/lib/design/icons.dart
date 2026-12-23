import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:paranoic/design/icon_set.dart';

/// The brand mark; decoded before the first frame, so it never pops in.
const logoImage = AssetImage('assets/images/paranoic_logo.png');

/// An icon from [iconPaths] in the app's one style, a soft bold line, tinted through `currentColor`.
/// The brand `'logo'` renders the crisp transparent Prism Vault emblem asset across the app.
class RefIcon extends StatelessWidget {
  const RefIcon(this.name, {super.key, this.size = 24, required this.color});
  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (name == 'logo') {
      return Image(
        image: logoImage,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => SvgPicture.string(
          iconSvg(name),
          width: size,
          height: size,
          theme: SvgTheme(currentColor: color),
        ),
      );
    }
    return SvgPicture.string(iconSvg(name), width: size, height: size, theme: SvgTheme(currentColor: color));
  }
}

final _cache = <String, String>{};

/// The SVG markup of [name].
String iconSvg(String name) => _cache.putIfAbsent(name, () {
      const open = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
          'stroke-linecap="round" stroke-linejoin="round"';
      final markup = iconMarkup[name];
      if (markup != null) return '$open stroke-width="1.7">$markup</svg>';
      final (body, details) = iconPaths[name] ?? iconPaths['issue']!;
      return '$open stroke-width="2">${[body, details].where((d) => d.isNotEmpty).map((d) => '<path d="$d"/>').join()}</svg>';
    });
