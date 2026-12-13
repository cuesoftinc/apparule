import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:material_ui/material_ui.dart';

/// InviteResponse — Accept and Decline for an event invite, the one answer
/// row the event page and the invites inbox share.
class InviteResponse extends StatelessWidget {
  const InviteResponse({
    required this.onAccept,
    required this.onDecline,
    super.key,
  });

  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Button(
          label: l10n.inviteAccept,
          size: ButtonSize.sm,
          onPressed: onAccept,
        ),
        Button(
          label: l10n.inviteDecline,
          kind: ButtonKind.secondary,
          size: ButtonSize.sm,
          onPressed: onDecline,
        ),
      ],
    );
  }
}
