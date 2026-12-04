import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The frame the email, code and age steps share in Figma: the large-title
/// [header], a scrolling [body] block (20 px sides, 16 px above), and the
/// [actions] block pinned to the bottom (20 px sides, 8 px above, 4 px
/// below) so the primary button stays above the keyboard.
class AuthStepScaffold extends StatelessWidget {
  const AuthStepScaffold({
    required this.header,
    required this.body,
    required this.actions,
    super.key,
  });

  final Widget header;
  final Widget body;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            header,
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s20,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s20,
                  AppSpaceTokens.s16,
                ),
                child: body,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s20,
                AppSpaceTokens.s8,
                AppSpaceTokens.s20,
                AppSpaceTokens.s4,
              ),
              child: actions,
            ),
          ],
        ),
      ),
    );
  }
}
