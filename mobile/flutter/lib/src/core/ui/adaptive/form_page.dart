import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_fill.dart';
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
/// Portrait: the [header] across the top, then the [media] as a band across
/// the full width above the [lead] beside the [body] and the [actions]
/// between the page margins. The band takes every row the form leaves, never
/// less than [portraitMediaShare] of the window height (nothing while the
/// keyboard is up), so no strip of ground stays under the actions.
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
    this.portraitMediaShare = 0.62,
    this.paneWidth = AdaptiveMetrics.sidePaneWidth,
    this.ground,
    super.key,
  });

  final Widget media;
  final Widget header;
  final Widget lead;
  final Widget body;
  final Widget actions;
  final double portraitMediaShare;

  /// The width of the landscape pane for a window width.
  final double Function(double windowWidth) paneWidth;

  /// The page ground; the Surface when null.
  final Color? ground;

  /// The phone parts' own side inset.
  static const double partInset = AppSpaceTokens.s16;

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
      body: AdaptiveMetrics.sideBySide(window)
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
    final minMedia = keyboard
        ? 0.0
        : (window.height * portraitMediaShare).roundToDouble();
    final content = window.width - 2 * margin;
    final twoColumns = content >= twoColumnMin;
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
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              lead,
              Padding(
                padding: const EdgeInsetsDirectional.only(start: partInset),
                child: _formColumn(),
              ),
            ],
          );

    return SafeArea(
      bottom: false,
      child: Column(
        children: <Widget>[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: margin - partInset),
            child: header,
          ),
          Expanded(
            child: _dismissKeyboard(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: MediaFillColumn(
                    viewport: box.maxHeight,
                    minMedia: minMedia,
                    media: _media(context),
                    content: Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        margin - partInset,
                        AppSpaceTokens.s32,
                        margin,
                        AppSpaceTokens.s32 +
                            MediaQuery.paddingOf(context).bottom,
                      ),
                      child: KeyedSubtree(key: formKey, child: form),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _landscape(BuildContext context, Size window) {
    final pane = paneWidth(window.width);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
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
                    child: LayoutBuilder(
                      builder: (context, box) {
                        // Like Welcome: the lead, the form and the actions
                        // stand together, centred in the pane; the actions
                        // pin to the foot only while the keyboard is up.
                        final pinned = keyboard;
                        final inset = EdgeInsetsDirectional.fromSTEB(
                          margin - partInset,
                          AppSpaceTokens.s8,
                          margin,
                          AppSpaceTokens.s16,
                        );
                        final content = Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            lead,
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: partInset,
                              ),
                              child: body,
                            ),
                            if (!pinned) ...<Widget>[
                              const SizedBox(height: AppSpaceTokens.s24),
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: partInset,
                                ),
                                child: actions,
                              ),
                            ],
                          ],
                        );
                        return SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: inset,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: math.max(
                                0,
                                box.maxHeight - inset.vertical,
                              ),
                            ),
                            child: Center(child: content),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (keyboard)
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
