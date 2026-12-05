import 'package:apparule/src/core/ui/coming_soon_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder for this route until the owning area builds the screen; the
/// route, its path and its typed parameters are already final.
class FashionWeekScreen extends StatelessWidget {
  const FashionWeekScreen({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context) =>
      const ComingSoonScreen(title: 'Fashion Week');
}
