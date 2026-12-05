import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// QuickReactions — the Figma `Quick Reactions` (277:1246) row, reused by
/// the story reply bar and the viewers sheet: one tappable emoji each.
class QuickReactions extends StatelessWidget {
  const QuickReactions({
    required this.onReact,
    this.reactions = const <String>['❤️', '🔥', '👏', '😍', '😂', '😮'],
    super.key,
  });

  final ValueChanged<String> onReact;
  final List<String> reactions;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          for (final emoji in reactions)
            AppTapArea(
              onPressed: () => onReact(emoji),
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: 'React $emoji',
              builder: (context, state) => SizedBox.square(
                dimension: 44,
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 28)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
