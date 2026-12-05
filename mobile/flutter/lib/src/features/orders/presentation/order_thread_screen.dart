import 'package:apparule/src/core/ui/coming_soon_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder for this route until the owning area builds the screen; the
/// route, its path and its typed parameters are already final.
class OrderThreadScreen extends StatelessWidget {
  const OrderThreadScreen({required this.orderId, super.key});

  final String orderId;

  @override
  Widget build(BuildContext context) =>
      const ComingSoonScreen(title: 'Order Thread');
}
