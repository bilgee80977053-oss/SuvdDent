import 'package:flutter/material.dart';

/// Timings for the Midnight experience. Motion never gates navigation or I/O.
abstract final class MidnightMotion {
  static const press = 90;
  static const release = 135;
  static const selection = 180;
  static const tab = 200;
  static const page = 250;
  static const success = 360;
  static const curve = Curves.easeOutCubic;

  static Duration duration(BuildContext context, int milliseconds) =>
      MediaQuery.disableAnimationsOf(context) ||
          MediaQuery.accessibleNavigationOf(context)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);
}

/// Keep native navigation/back gestures. Add a restrained fade to the
/// Android/web route content without creating additional routes or semantics.
class MidnightPageTransitions extends PageTransitionsBuilder {
  const MidnightPageTransitions();

  @override
  Duration get transitionDuration =>
      const Duration(milliseconds: MidnightMotion.page);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MidnightMotion.duration(context, MidnightMotion.page) ==
        Duration.zero) {
      return child;
    }
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: MidnightMotion.curve)),
      child: child,
    );
  }
}
