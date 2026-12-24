/// The app's one page route: slow slide, decelerate in, accelerate out.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// [token], or zero when the OS "Remove animations" setting is on.
Duration motionDuration(BuildContext context, Duration token) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
    ? AppDuration.instant
    : token;

/// A route to [builder]'s page using the shared motion tokens; instant under
/// the OS "Remove animations" setting.
PageRoute<T> appRoute<T>(BuildContext context, WidgetBuilder builder) {
  final duration = motionDuration(context, AppDuration.slow);
  return PageRouteBuilder<T>(
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (context, animation, secondary, child) {
      final slide = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
          .animate(
            CurvedAnimation(
              parent: animation,
              curve: AppCurve.decelerate,
              reverseCurve: AppCurve.accelerate,
            ),
          );
      return SlideTransition(position: slide, child: child);
    },
  );
}
