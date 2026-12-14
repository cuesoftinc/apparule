import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/auth/presentation/auth_hero.dart';
import 'package:material_ui/material_ui.dart';

/// The frame the email, code and age steps share in Figma: the inline
/// [header], the page [lead], a scrolling [body] form (20 px sides, 12 px
/// above) and the [actions] block pinned to the bottom (20 px sides, 12 px
/// above, 34 px below the button at least, the Figma Actions block) so the
/// primary button stays above the keyboard. On a medium or expanded window
/// the step is a whole-screen form beside or under the Welcome hero photo
/// (C84, [AdaptiveFormPage]); a step outside sign-in names its own [media].
class AuthStepScaffold extends StatelessWidget {
  const AuthStepScaffold({
    required this.header,
    required this.lead,
    required this.body,
    required this.actions,
    this.media = const AuthHeroPhoto(),
    super.key,
  });

  /// The Figma Actions block ends 34 px above the screen's bottom edge on
  /// iOS and Android.
  static const double _actionsFloor = 34;

  final Widget header;
  final Widget lead;
  final Widget body;
  final Widget actions;

  /// The picture beside or above the form on a medium or expanded window:
  /// the Welcome's for the sign-in steps.
  final Widget media;

  @override
  Widget build(BuildContext context) {
    if (!context.windowClass.isCompact) {
      return AdaptiveFormPage(
        media: media,
        header: header,
        lead: lead,
        body: body,
        actions: actions,
        singleColumn: true,
      );
    }
    return Scaffold(
      body: SafeArea(
        minimum: const EdgeInsets.only(bottom: _actionsFloor),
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
                    AppLayoutTokens.pageMargin,
                    AppSpaceTokens.s12,
                    AppLayoutTokens.pageMargin,
                    AppLayoutTokens.blockGap,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      body,
                      const SizedBox(height: AppLayoutTokens.blockGap),
                      actions,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
