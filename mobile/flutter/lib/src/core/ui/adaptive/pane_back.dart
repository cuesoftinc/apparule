import 'package:material_ui/material_ui.dart';

/// Marks a screen drawn as a detail pane: its Back closes the pane instead of
/// leaving the route that holds the panes.
class PaneBack extends InheritedWidget {
  const PaneBack({required this.onBack, required super.child, super.key});

  final VoidCallback onBack;

  /// Runs the enclosing pane's close and returns true, or returns false when
  /// the screen is not inside a pane.
  static bool close(BuildContext context) {
    final pane = context.getInheritedWidgetOfExactType<PaneBack>();
    if (pane == null) return false;
    pane.onBack();
    return true;
  }

  @override
  bool updateShouldNotify(PaneBack oldWidget) => false;
}
