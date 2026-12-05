import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// RequestBanner — the Figma `Request Banner` (278:1463): the strip over a
/// message request: who wants to talk, Accept and Decline, and the note
/// that declining mutes the person for 30 days.
class RequestBanner extends StatelessWidget {
  const RequestBanner({
    required this.title,
    required this.onAccept,
    required this.onDecline,
    this.note = 'Declining mutes this person for 30 days',
    this.acceptLabel = 'Accept',
    this.declineLabel = 'Decline',
    super.key,
  });

  final String title;
  final String note;
  final String acceptLabel;
  final String declineLabel;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      decoration: BoxDecoration(
        color: colors.bgRaised,
        borderRadius: BorderRadius.circular(context.appRadii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: type.bodyStrong.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          Row(
            children: <Widget>[
              Expanded(
                child: Button(label: acceptLabel, onPressed: onAccept),
              ),
              const SizedBox(width: AppSpaceTokens.s8),
              Expanded(
                child: Button(
                  label: declineLabel,
                  onPressed: onDecline,
                  kind: ButtonKind.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Text(note, style: type.caption.copyWith(color: colors.textSecondary)),
        ],
      ),
    );
  }
}
