import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Live Badge` Kind axis (282:1534).
enum LiveBadgeKind { live, replay }

/// LiveBadge — the Figma `Live Badge` set (282:1534): a 24 px pill. Live is
/// the red on-air pill (state/live-badge, white label, both themes, D91);
/// Replay marks a finished broadcast on a dark media pill.
class LiveBadge extends StatelessWidget {
  const LiveBadge({this.kind = LiveBadgeKind.live, this.label, super.key});

  final LiveBadgeKind kind;

  /// Visible text; "LIVE" or "REPLAY" when null.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final live = kind == LiveBadgeKind.live;
    final text =
        label ??
        (live ? context.l10n.uiBLiveBadge : context.l10n.liveViewerReplay);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
        decoration: BoxDecoration(
          color: live ? colors.stateLiveBadge : colors.overlayScrim,
          borderRadius: BorderRadius.circular(context.appRadii.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: colors.textOnMedia,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s4),
            Text(
              text,
              maxLines: 1,
              style: context.appType.label.copyWith(color: colors.textOnMedia),
            ),
          ],
        ),
      ),
    );
  }
}
