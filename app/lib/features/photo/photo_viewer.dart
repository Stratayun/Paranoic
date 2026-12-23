import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/theme.dart';

/// The flying copy: the thumbnail's 12 dp corners straighten to the viewer's square edge along the flight.
Widget photoFlightShuttle(BuildContext flightContext, Animation<double> animation, HeroFlightDirection direction,
    BuildContext fromContext, BuildContext toContext) {
  final to = (direction == HeroFlightDirection.push ? toContext : fromContext).widget as Hero;
  final curved = CurvedAnimation(parent: animation, curve: Ease.photo);
  return AnimatedBuilder(animation: curved, builder: (context, _) => ClipRRect(
    borderRadius: BorderRadius.circular(12 * (1 - curved.value)),
    child: to.child,
  ));
}

