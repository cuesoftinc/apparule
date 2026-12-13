import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Live Badge` Kind axis (282:1534).
enum LiveBadgeKind { live, replay }

/// LiveBadge — the Figma `Live Badge` set (282:1534): Live is the red on-air
/// pill (state/live-badge, white label, both themes, D91); Replay marks a
/// finished broadcast on the overlay scrim.
class LiveBadge extends StatelessWidget {
  const LiveBadge({this.kind = LiveBadgeKind.live, this.label, super.key});

  final LiveBadgeKind kind;

  /// Visible text; "LIVE" or "REPLAY" when null.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final live = kind == LiveBadgeKind.live;
    final text =
        label ??
        (live ? context.l10n.uiBLiveBadge : context.l10n.liveViewerReplay);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: AppMediaPill(
        label: text,
        dot: true,
        size: AppPillSize.sm,
        tone: live ? AppPillTone.live : AppPillTone.scrim,
      ),
    );
  }
}
