import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:material_ui/material_ui.dart';

/// SharedLookCard — the Figma `Shared Look Card` (278:1588): a look shared
/// in a chat. The look wide, its name, "Designer · price" (price through
/// `formatMoney`), and a View Look button; it is the body of a Shared Look
/// [MessageBubble].
class SharedLookCard extends StatelessWidget {
  const SharedLookCard({
    required this.title,
    required this.subtitle,
    required this.image,
    required this.onOpen,
    this.openLabel = 'View Look',
    super.key,
  });

  final String title;
  final String subtitle;
  final ImageProvider<Object>? image;
  final VoidCallback? onOpen;
  final String openLabel;

  @override
  Widget build(BuildContext context) {
    return MessageCardBody(
      title: title,
      subtitle: subtitle,
      image: image,
      large: true,
      actionLabel: openLabel,
      onAction: onOpen,
    );
  }
}
