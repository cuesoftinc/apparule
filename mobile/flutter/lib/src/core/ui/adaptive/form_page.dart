import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// A whole-screen form for medium and expanded windows (C84): never the
/// phone form in a column.
///
/// Landscape: the [media] fills the left of the window from edge to edge
/// and the form stands in the pane beside it as the phone step does: the
/// [header] at the top, the [lead] and the [body] scrolling under it, and
/// the [actions] pinned to the bottom so they stay above the keyboard.
///
/// Portrait: the [header] across the top, the [media] as a band across the
/// full width ([portraitMediaShare] of the window height; it folds away
/// while the keyboard is up), then the [lead] beside the [body] and the
/// [actions] between the page margins.
///
/// [header] and [lead] carry the phone parts' own 16 px sides (AppHeader,
/// AppPageLead), so the page insets them by the margin less 16; [body] and
/// [actions] get the full margin.
class AdaptiveFormPage extends StatelessWidget {
  const AdaptiveFormPage({
    required this.media,
    required this.header,
    required this.lead,
    required this.body,
    required this.actions,
    this.portraitMediaShare = 0.5,
    this.ground,
    this.singleColumn = false,
    super.key,
  });

  final Widget media;
  final Widget header;
  final Widget lead;
  final Widget body;
  final Widget actions;
  final double portraitMediaShare;

  /// The page ground; the Surface when null.
  final Color? ground;

  /// Portrait keeps the lead above the form in one centred column, however
  /// wide the window: a lead beside the form is too narrow for its sentence.
  final bool singleColumn;

  /// The phone parts' own side inset.
  static const double partInset = AppLayoutTokens.pageMargin;

  /// The least room under the pinned actions of the landscape pane: the
  /// phone step's Actions floor.
  static const double actionsFloor = 34;

  /// The narrowest content that takes the lead and the form side by side.
  static const double twoColumnMin = 600;

  /// The form's box, for layout tests.
  @visibleForTesting
  static const Key formKey = ValueKey<String>('form-page-form');

  /// The media's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('form-page-media');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: ground ?? context.appColors.bgSurface,
      body: AdaptiveMetrics.isLandscape(window)
          ? _landscape(context, window)
          : _portrait(context, window),
    );
  }

  /// The media box shows the Raised fill until its picture decodes.
  Widget _media(BuildContext context) => SizedBox.expand(
    key: mediaKey,
    child: ColoredBox(
      color: context.appColors.bgRaised,
      child: ClipRect(child: media),
    ),
  );

  Widget _dismissKeyboard({required Widget child}) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
    child: child,
  );

  Widget _formColumn() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      body,
      const SizedBox(height: AppSpaceTokens.s24),
      actions,
    ],
  );

  Widget _portrait(BuildContext context, Size window) {
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final motion = context.appMotion;
    final mediaHeight = keyboard
        ? 0.0
        : (window.height * portraitMediaShare).roundToDouble();
    final content = window.width - 2 * margin;
    final twoColumns = !singleColumn && content >= twoColumnMin;
    final leadWidth = (content * 0.4).clamp(240.0, 400.0).roundToDouble();

    final Widget form = twoColumns
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: leadWidth + partInset, child: lead),
              const SizedBox(width: AdaptiveMetrics.columnGap - partInset),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AdaptiveMetrics.readableWidth,
                    ),
                    child: _formColumn(),
                  ),
                ),
              ),
            ],
          )
        : Align(
            alignment: AlignmentDirectional.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AdaptiveMetrics.readableWidth + partInset,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  lead,
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: partInset),
                    child: _formColumn(),
                  ),
                ],
              ),
            ),
          );

    return SafeArea(
      bottom: false,
      child: Column(
        children: <Widget>[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: margin - partInset),
            child: header,
          ),
          AnimatedContainer(
            duration: context.reduceMotion ? Duration.zero : motion.base,
            curve: motion.standardEasing,
            height: mediaHeight,
            child: _media(context),
          ),
          Expanded(
            child: _dismissKeyboard(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsetsDirectional.fromSTEB(
                  margin - partInset,
                  AppSpaceTokens.s32,
                  margin,
                  AppSpaceTokens.s32 + MediaQuery.paddingOf(context).bottom,
                ),
                child: KeyedSubtree(key: formKey, child: form),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _landscape(BuildContext context, Size window) {
    final pane = AdaptiveMetrics.sidePaneWidth(window.width);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    return Row(
      children: <Widget>[
        Expanded(child: _media(context)),
        SizedBox(
          width: pane,
          child: SafeArea(
            left: false,
            minimum: const EdgeInsets.only(bottom: actionsFloor),
            child: Column(
              key: formKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: margin - partInset),
                  child: header,
                ),
                Expanded(
                  child: _dismissKeyboard(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsetsDirectional.fromSTEB(
                        margin - partInset,
                        AppSpaceTokens.s8,
                        margin,
                        AppSpaceTokens.s16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          lead,
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: partInset,
                            ),
                            child: body,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s8,
                    margin,
                    0,
                  ),
                  child: actions,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
