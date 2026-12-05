import 'package:apparule/src/core/ui/coming_soon_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder for this route until the owning area builds the screen; the
/// route, its path and its typed parameters are already final.
class StoryViewerScreen extends StatelessWidget {
  const StoryViewerScreen({required this.username, super.key});

  final String username;

  @override
  Widget build(BuildContext context) => const ComingSoonScreen(title: 'Story');
}
