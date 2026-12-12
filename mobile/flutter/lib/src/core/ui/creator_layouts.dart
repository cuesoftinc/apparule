import 'dart:ui' as ui;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// A creation form for medium and expanded windows (C84): the thing being
/// made (the post's photos, the Reel's or the story's poster) beside or
/// above the fields, never the phone form in a column.
///
/// Landscape: the [preview] fills the left of the window from edge to edge
/// and the form stands in the pane beside it: the [header] at the top, the
/// [primary] then the [secondary] fields scrolling, the [footnote] and the
/// [actions] pinned at the bottom.
///
/// Portrait: the [header] across the top, the [preview] as a band across
/// the full width ([portraitPreviewShare] of the height; it folds away while
/// the keyboard is up), then the [primary] fields beside the [secondary]
/// ones (one column when there are no secondary fields or the content is
/// narrower than 600) and a footer row with the [footnote] at its start and
/// the [actions] at its end.
///
/// [header] carries the phone part's own 16 px sides (AppHeader), so the
/// page insets it by the margin less 16; the fields get the full margin.
class CreatorFormPage extends StatelessWidget {
  const CreatorFormPage({
    required this.header,
    required this.preview,
    required this.primary,
    this.secondary = const <Widget>[],
    this.footnote,
    this.actions,
    this.portraitPreviewShare = 0.42,
    this.previewGround,
    super.key,
  });

  final Widget header;

  /// The work in progress, laid out to fill its box.
  final Widget preview;
  final List<Widget> primary;
  final List<Widget> secondary;

  /// A line beside or over the actions (the rules note).
  final Widget? footnote;
  final Widget? actions;
  final double portraitPreviewShare;

  /// The preview box's fill; the Raised fill when null.
  final Color? previewGround;

  /// The phone header's own side inset.
  static const double partInset = AppLayoutTokens.pageMargin;

  /// The least room under the pinned actions (the phone Actions floor).
  static const double actionsFloor = 34;

  /// The narrowest content that takes two columns of fields.
  static const double twoColumnMin = 600;

  /// The preview's box, for layout tests.
  @visibleForTesting
  static const Key previewKey = ValueKey<String>('creator-form-preview');

  /// The fields' box, for layout tests.
  @visibleForTesting
  static const Key formKey = ValueKey<String>('creator-form-fields');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: AdaptiveMetrics.isLandscape(window)
          ? _landscape(context, window)
          : _portrait(context, window),
    );
  }

  Widget _preview(BuildContext context) => SizedBox.expand(
    key: previewKey,
    child: ColoredBox(
      color: previewGround ?? context.appColors.bgRaised,
      child: ClipRect(child: preview),
    ),
  );

  Widget _dismissKeyboard({required Widget child}) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
    child: child,
  );

  static Widget _fields(List<Widget> children, {bool grow = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpaceTokens.s16,
    children: <Widget>[
      for (final child in children)
        if (child is CreatorGrow)
          grow
              ? Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: child.minHeight),
                    child: child.child,
                  ),
                )
              : child.child
        else
          child,
    ],
  );

  /// Whether a field takes the room the pane leaves under the others.
  bool get _grows =>
      <Widget>[...primary, ...secondary].any((child) => child is CreatorGrow);

  Widget _portrait(BuildContext context, Size window) {
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final padding = MediaQuery.paddingOf(context);
    final previewHeight = keyboard
        ? 0.0
        : (window.height * portraitPreviewShare).roundToDouble();
    final content = window.width - 2 * margin;
    final twoColumns = secondary.isNotEmpty && content >= twoColumnMin;
    final actionsWidth = AdaptiveMetrics.actionsColumnWidth(content);
    final note = footnote;
    final act = actions;

    final form = twoColumns
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AdaptiveMetrics.columnGap,
            children: <Widget>[
              Expanded(child: _fields(primary)),
              Expanded(child: _fields(secondary)),
            ],
          )
        : _fields(<Widget>[...primary, ...secondary]);

    final footer = note != null || act != null
        ? Padding(
            padding: EdgeInsets.fromLTRB(
              margin,
              AppSpaceTokens.s8,
              margin,
              padding.bottom > actionsFloor ? padding.bottom : actionsFloor,
            ),
            child: Row(
              spacing: AdaptiveMetrics.columnGap,
              children: <Widget>[
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: note ?? const SizedBox.shrink(),
                  ),
                ),
                if (act != null) SizedBox(width: actionsWidth, child: act),
              ],
            ),
          )
        : null;

    // The preview takes at least [portraitPreviewShare] of the window and
    // every row the fields and the footer leave, so no blank band sits
    // between the fields and the actions (C84); it folds away while the
    // keyboard is up, and the fields scroll when they need more room.
    return Padding(
      padding: EdgeInsets.only(top: padding.top),
      child: CustomMultiChildLayout(
        delegate: _PortraitFill(minPreview: previewHeight),
        children: <Widget>[
          LayoutId(
            id: _PortraitPart.header,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: margin - partInset),
              child: header,
            ),
          ),
          LayoutId(id: _PortraitPart.preview, child: _preview(context)),
          LayoutId(
            id: _PortraitPart.form,
            child: _dismissKeyboard(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  margin,
                  AppSpaceTokens.s24,
                  margin,
                  AppSpaceTokens.s24,
                ),
                child: KeyedSubtree(key: formKey, child: form),
              ),
            ),
          ),
          if (footer != null) LayoutId(id: _PortraitPart.footer, child: footer),
        ],
      ),
    );
  }

  Widget _landscape(BuildContext context, Size window) {
    final pane = AdaptiveMetrics.sidePaneWidth(window.width);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final note = footnote;
    final act = actions;
    return Row(
      children: <Widget>[
        Expanded(child: _preview(context)),
        SizedBox(
          width: pane,
          child: SafeArea(
            left: false,
            minimum: const EdgeInsets.only(bottom: actionsFloor),
            child: Column(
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
                        final fields = _fields(<Widget>[
                          ...primary,
                          ...secondary,
                        ], grow: _grows);
                        return SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpaceTokens.s16,
                          ).add(EdgeInsets.symmetric(horizontal: margin)),
                          // A growing field (the caption) takes the rows the
                          // other fields leave above the actions, so the
                          // pane has no empty patch (C84); the fields
                          // scroll when they need more room.
                          child: KeyedSubtree(
                            key: formKey,
                            child: _grows
                                ? ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight:
                                          (box.maxHeight -
                                                  AppSpaceTokens.s2 *
                                                      AppSpaceTokens.s16)
                                              .clamp(0.0, double.infinity),
                                    ),
                                    child: IntrinsicHeight(child: fields),
                                  )
                                : fields,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (note != null || act != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      margin,
                      AppSpaceTokens.s8,
                      margin,
                      0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpaceTokens.s12,
                      children: <Widget>[?note, ?act],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Marks the field of a [CreatorFormPage] that grows into the room its
/// landscape pane leaves under the other fields (the caption): never less
/// than [minHeight]. Elsewhere it is laid out at its own height.
class CreatorGrow extends StatelessWidget {
  const CreatorGrow({required this.child, this.minHeight = 0, super.key});

  final Widget child;
  final double minHeight;

  @override
  Widget build(BuildContext context) => child;
}

/// A portrait picture (a story or Reel poster) shown whole in a box of any
/// shape: the picture contained in the middle over a soft, blurred copy of
/// itself that fills the rest, so the box never shows bare bands.
class CreatorPreview extends StatelessWidget {
  const CreatorPreview({
    required this.image,
    this.child,
    this.radius = 20,
    this.inset = AppSpaceTokens.s24,
    super.key,
  });

  /// The poster; the Raised fill shows while it is null or decoding.
  final ImageProvider<Object>? image;

  /// What plays instead of the still (a clip), drawn in the poster's box.
  final Widget? child;
  final double radius;

  /// The room kept around the whole picture inside the box.
  final double inset;

  /// The poster's width over its height.
  static const double aspect = 9 / 16;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    return LayoutBuilder(
      builder: (context, box) {
        final roomW = (box.maxWidth - 2 * inset).clamp(0.0, double.infinity);
        final roomH = (box.maxHeight - 2 * inset).clamp(0.0, double.infinity);
        var h = roomH;
        var w = h * aspect;
        if (w > roomW) {
          w = roomW;
          h = w / aspect;
        }
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (image != null)
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                child: Image(
                  image: image,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                ),
              ),
            // A light scrim: the blurred picture still reads as the
            // picture's own colours around it.
            if (image != null)
              ColoredBox(
                color: context.appColors.overlayScrim.withValues(alpha: 0.3),
              ),
            Center(
              child: SizedBox(
                width: w,
                height: h,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: ColoredBox(
                    color: context.appColors.bgRaised,
                    child:
                        child ??
                        (image == null
                            ? const SizedBox.shrink()
                            : Image(
                                image: image,
                                fit: BoxFit.cover,
                                excludeFromSemantics: true,
                              )),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The designers' photo the designer-only pages show on a wide window.
const String designerGatePhoto = 'assets/onboarding/designers.jpg';

/// A designer-only page for a viewer who is not one (Reels are for
/// designers), on a medium or expanded window (C84): the designers' photo
/// across the window, the lock, the title and the line beside or under it,
/// and Become a Designer, never a small card centred on the ground.
class DesignerGatePage extends StatelessWidget {
  const DesignerGatePage({
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    required this.onClose,
    this.icon = AppIcons.lock,
    super.key,
  });

  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;

  /// Back out of the page (the top row's close).
  final VoidCallback onClose;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AdaptiveMediaPage(
      topRow: Row(
        children: <Widget>[
          AppIconButton(
            icon: AppIcons.chevronLeft,
            style: AppIconButtonStyle.bare,
            semanticLabel: context.l10n.storyBackLabel,
            onPressed: onClose,
          ),
        ],
      ),
      mediaBuilder: (context, _) => const Image(
        image: AssetImage(designerGatePhoto),
        fit: BoxFit.cover,
        alignment: Alignment(0, -0.4),
        excludeFromSemantics: true,
      ),
      copyBuilder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.accentTint,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: AppIconTokens.md,
              color: colors.accentDefault,
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s4),
          Text(title, style: type.display.copyWith(color: colors.textPrimary)),
          Text(body, style: type.body.copyWith(color: colors.textSecondary)),
        ],
      ),
      actions: Button(label: actionLabel, expand: true, onPressed: onAction),
    );
  }
}

/// True on a window that takes the iPad layouts (C84).
extension CreatorWindow on BuildContext {
  bool get creatorWide => !windowClass.isCompact;
}

enum _PortraitPart { header, preview, form, footer }

/// Lays out [CreatorFormPage]'s portrait parts top to bottom: the header and
/// the footer at their own height, the fields at theirs (scrolling past the
/// room left over a [minPreview] preview), and the preview in every row
/// left between them.
class _PortraitFill extends MultiChildLayoutDelegate {
  _PortraitFill({required this.minPreview});

  final double minPreview;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints(maxWidth: size.width, minWidth: size.width);
    final header = hasChild(_PortraitPart.header)
        ? layoutChild(_PortraitPart.header, loose)
        : Size.zero;
    final footer = hasChild(_PortraitPart.footer)
        ? layoutChild(_PortraitPart.footer, loose)
        : Size.zero;
    final room = (size.height - header.height - footer.height).clamp(
      0.0,
      double.infinity,
    );
    final form = layoutChild(
      _PortraitPart.form,
      loose.copyWith(maxHeight: (room - minPreview).clamp(0.0, room)),
    );
    final preview = minPreview == 0
        ? 0.0
        : (room - form.height).clamp(0.0, room);
    layoutChild(
      _PortraitPart.preview,
      BoxConstraints.tightFor(width: size.width, height: preview),
    );
    positionChild(_PortraitPart.header, Offset.zero);
    positionChild(_PortraitPart.preview, Offset(0, header.height));
    positionChild(_PortraitPart.form, Offset(0, header.height + preview));
    if (hasChild(_PortraitPart.footer)) {
      positionChild(
        _PortraitPart.footer,
        Offset(0, size.height - footer.height),
      );
    }
  }

  @override
  bool shouldRelayout(_PortraitFill oldDelegate) =>
      minPreview != oldDelegate.minPreview;
}
