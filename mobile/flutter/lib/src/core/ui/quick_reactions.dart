import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// QuickReactions — the Figma `Quick Reactions` (277:1246) row, reused by
/// the story reply bar and the viewers sheet: one tappable emoji each.
class QuickReactions extends StatelessWidget {
  const QuickReactions({
    required this.onReact,
    this.reactions = const <String>['❤️', '🔥', '👏', '😍', '😂', '😮'],
    this.emojiSize = 28,
    this.packed = false,
    super.key,
  });

  final ValueChanged<String> onReact;
  final List<String> reactions;

  /// The emoji size: 28 on the story bars, 20 in the Comments Sheet.
  final double emojiSize;

  /// Boxes side by side in the middle (the Comments Sheet) instead of spread
  /// to the edges.
  final bool packed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        mainAxisAlignment: packed
            ? MainAxisAlignment.center
            : MainAxisAlignment.spaceBetween,
        children: <Widget>[
          // Each box is 44 wide and shrinks together when the row is narrower.
          for (final emoji in reactions)
            Flexible(
              child: AppTapArea(
                onPressed: () => onReact(emoji),
                radius: BorderRadius.circular(context.appRadii.full),
                semanticLabel: context.l10n.uiBReactEmoji(emoji),
                builder: (context, state) => SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Text(emoji, style: TextStyle(fontSize: emojiSize)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
