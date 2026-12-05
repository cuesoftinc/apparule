import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The frame the email, code and age steps share in Figma: the inline
/// [header], the page [lead], a scrolling [body] form (16 px sides, 8 px
/// above) and the [actions] block pinned to the bottom (16 px sides, 8 px
/// above, at least 16 px below) so the primary button stays above the
/// keyboard.
class AuthStepScaffold extends StatelessWidget {
  const AuthStepScaffold({
    required this.header,
    required this.lead,
    required this.body,
    required this.actions,
    super.key,
  });

  final Widget header;
  final Widget lead;
  final Widget body;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        minimum: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
        child: Column(
          children: <Widget>[
            header,
            lead,
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s8,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                  ),
                  child: body,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s8,
                AppSpaceTokens.s16,
                0,
              ),
              child: actions,
            ),
          ],
        ),
      ),
    );
  }
}
