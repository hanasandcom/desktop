import 'package:material_ui/material_ui.dart';

/// Track only the routes belonging to this inventory instance. A workspace
/// change can replace the inventory underneath an open terminal.
class HostDialogs {
  final _routes = <Route<dynamic>>[];

  Future<T?> show<T>(
      {required BuildContext context,
      required WidgetBuilder builder,
      bool barrierDismissible = true}) async {
    final route = DialogRoute<T>(
        context: context,
        builder: builder,
        barrierDismissible: barrierDismissible);
    _routes.add(route);
    try {
      return await Navigator.of(context, rootNavigator: true).push(route);
    } finally {
      _routes.remove(route);
    }
  }

  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final route in _routes.reversed.toList()) {
        if (route.isActive) route.navigator?.removeRoute(route);
      }
    });
  }
}
