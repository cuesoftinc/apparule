import 'package:apparule/src/routing/routes.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Back to the previous screen, or Home when this one opened cold.
void leaveScreen(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    const HomeRoute().go(context);
  }
}
