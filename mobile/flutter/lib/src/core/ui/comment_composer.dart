import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// CommentComposer — the Figma `Composer` row on Post Detail and the
/// Comments Sheet: a 32 dp person avatar, a 44 dp pill field and a 44 dp
/// send button, 64 dp tall. The field posts on the keyboard's send key too.
class CommentComposer extends StatelessWidget {
  const CommentComposer({
    required this.controller,
    required this.hint,
    required this.sendLabel,
    required this.onSend,
    this.focusNode,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final String sendLabel;
  final VoidCallback onSend;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadiusTokens.full),
      borderSide: BorderSide(color: color),
    );
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: AppSpaceTokens.s16,
          end: AppSpaceTokens.s8,
        ),
        child: Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.bgRaised,
                shape: BoxShape.circle,
                border: Border.all(color: colors.lineHairline),
              ),
              child: Icon(AppIcons.user, size: 19, color: colors.textSecondary),
            ),
            Expanded(
              child: SizedBox(
                height: 44,
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  onChanged: onChanged,
                  onSubmitted: (_) => onSend(),
                  textInputAction: TextInputAction.send,
                  cursorColor: colors.accentDefault,
                  style: type.body.copyWith(color: colors.textPrimary),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: type.body.copyWith(color: colors.textSecondary),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s16,
                    ),
                    border: border(colors.lineHairline),
                    enabledBorder: border(colors.lineHairline),
                    focusedBorder: border(colors.accentDefault),
                  ),
                ),
              ),
            ),
            AppTapArea(
              onPressed: onSend,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: sendLabel,
              builder: (context, state) => SizedBox.square(
                dimension: 44,
                child: Icon(
                  AppIcons.messages,
                  size: 24,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
