import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The iPad layouts the You pages share (profile, follow lists, settings,
/// the vault, earnings, designer onboarding and ads; C84): each page fills
/// the region beside the rail, its parts on the page margins and its lists
/// in as many columns as the width holds. Phones never take these paths.
bool isYouWide(BuildContext context) => !context.windowClass.isCompact;

/// Whether a You form lays itself out as a whole-screen [YouFormPage]: an
/// iPad window, and not drawn in the Settings detail pane (which keeps the
/// phone form at the pane's width).
bool isYouFormWide(BuildContext context) =>
    isYouWide(context) && !PaneBack.inPane(context);

abstract final class YouMetrics {
  /// The phone parts' own side inset (AppHeader, AppFlatRow, UserRow).
  static const double partInset = AppLayoutTokens.pageMargin;

  /// The page margin of the window: 32, or 40 from 840 up.
  static double margin(BuildContext context) =>
      AdaptiveMetrics.pageMargin(context.windowSize.width);

  /// The inset that puts a phone part's content on the page margin.
  static double sideInset(BuildContext context) => margin(context) - partInset;

  /// How many columns of at least [min] fit [width], from 1 to [max].
  static int columnsFor(double width, {double min = 300, int max = 3}) =>
      (width / min).floor().clamp(1, max);

  /// [min] grown with the text size, so large text takes fewer columns.
  static double scaledMin(BuildContext context, double min) =>
      MediaQuery.textScalerOf(context).scale(min);
}

/// A phone page's parts moved onto the page margins of the region: the
/// child is inset by the page margin less its parts' own [partSide] on both
/// sides and reads that narrower size. On a phone it is the child alone.
class YouInset extends StatelessWidget {
  const YouInset({
    required this.child,
    this.partSide = YouMetrics.partInset,
    super.key,
  });

  final Widget child;

  /// The side inset the page's own parts already carry (the 20 page margin).
  final double partSide;

  @override
  Widget build(BuildContext context) {
    if (!isYouWide(context)) return child;
    final inset = YouMetrics.margin(context) - partSide;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: MediaQuery(
        data: media.copyWith(
          size: Size(media.size.width - 2 * inset, media.size.height),
        ),
        child: child,
      ),
    );
  }
}

/// [children] laid left to right in lines of as many columns of at least
/// [minColumn] as the width holds (at most [maxColumns]), so reading order
/// stays row by row. One column is the children stacked as on a phone.
class YouColumns extends StatelessWidget {
  const YouColumns({
    required this.children,
    this.minColumn = 300,
    this.maxColumns = 3,
    this.gap = AppSpaceTokens.s24,
    this.runGap = 0,
    super.key,
  });

  final List<Widget> children;
  final double minColumn;
  final int maxColumns;

  /// Between two columns.
  final double gap;

  /// Between two lines.
  final double runGap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = YouMetrics.columnsFor(
        constraints.maxWidth,
        min: YouMetrics.scaledMin(context, minColumn),
        max: maxColumns,
      );
      if (columns == 1) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: runGap,
          children: children,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: runGap,
        children: <Widget>[
          for (var i = 0; i < children.length; i += columns)
            _youLine(
              <Widget>[
                for (var j = i; j < i + columns && j < children.length; j++)
                  children[j],
              ],
              columns: columns,
              gap: gap,
            ),
        ],
      );
    },
  );
}

/// One line of [columns] equal cells holding [cells], tops aligned (the
/// last line may be short; its empty cells keep the column widths).
Widget _youLine(
  List<Widget> cells, {
  required int columns,
  double gap = AppSpaceTokens.s24,
}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  spacing: gap,
  children: <Widget>[
    for (var k = 0; k < columns; k++)
      Expanded(child: k < cells.length ? cells[k] : const SizedBox.shrink()),
  ],
);

/// A You page form on an iPad window (C84), the family's [AdaptiveFormPage]:
/// a picture that belongs to the form ([media]: the account's photo, the
/// campaign's creative, the designer photo) beside the form in landscape
/// and as a band above it in portrait, the bar with [title] and Back, the
/// [lead] (an AppPageLead) beside the [fields], and the
/// [actions] stacked under them (pinned at the foot of the landscape pane).
class YouFormPage extends StatelessWidget {
  const YouFormPage({
    required this.media,
    required this.title,
    required this.backLabel,
    required this.lead,
    required this.fields,
    required this.actions,
    this.onBack,
    this.trailing,
    this.portraitMediaShare = 0.4,
    super.key,
  });

  final Widget media;
  final String title;
  final String backLabel;
  final VoidCallback? onBack;
  final Widget? trailing;
  final Widget lead;

  /// The form, a non-scrolling column (the page scrolls it).
  final Widget fields;

  /// The buttons, primary first.
  final List<Widget> actions;
  final double portraitMediaShare;

  @override
  Widget build(BuildContext context) => AdaptiveFormPage(
    media: media,
    portraitMediaShare: portraitMediaShare,
    header: AppHeader(
      title: title,
      onBack: onBack,
      backLabel: backLabel,
      trailing: trailing,
    ),
    lead: lead,
    body: fields,
    // The buttons on one line at the end, each at its designed size, never
    // stretched across the pane.
    actions: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: youActions(context, actions),
    ),
  );
}

/// A picture that fills its box keeping the top of the picture (a standing
/// person's face stays in a wide portrait band, [FocusPhoto.head]), or the
/// Raised fill while it is missing (the box under it draws the fill).
class YouCoverImage extends StatelessWidget {
  const YouCoverImage({
    required this.image,
    this.alignment = FocusPhoto.head,
    super.key,
  });

  final ImageProvider<Object>? image;

  /// Where the crop keeps the subject: the head of a standing person by
  /// default; a photo whose subject sits lower names its own.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    if (image == null) return const SizedBox.expand();
    return Image(
      image: image,
      fit: BoxFit.cover,
      alignment: alignment,
      width: double.infinity,
      height: double.infinity,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => const SizedBox.expand(),
    );
  }
}

/// The designer photo of the first-run Sell Made to Measure page, the
/// picture of the designer forms.
const String youDesignerPhoto = 'assets/onboarding/designers.jpg';

/// The designer photo's crop: she sits at her machine, her face a third of
/// the way down (the onboarding page's own alignment).
const Alignment youDesignerPhotoAlignment = Alignment(0, -0.4);

/// A page's pinned buttons on an iPad window: one line at the end of the
/// page, primary last (on the right), each at most [maxWidth], instead of
/// buttons stretched across the region. On a phone the stack as given.
List<Widget> youActions(
  BuildContext context,
  List<Widget> buttons, {
  double maxWidth = 280,
}) {
  if (!isYouWide(context) || buttons.isEmpty) return buttons;
  return <Widget>[
    Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        for (final button in buttons.reversed)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: button,
            ),
          ),
      ],
    ),
  ];
}

/// A page's buttons on an iPad window where its Figma iPad master puts
/// them directly under the content rather than pinned at the window's foot
/// (Delete Account, 1005:15781): one line from the page's start in the
/// order given (the master's first button first), each at most [maxWidth].
Widget youInlineActions(List<Widget> buttons, {double maxWidth = 280}) =>
    Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s16),
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          for (final button in buttons)
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: button,
              ),
            ),
        ],
      ),
    );

/// A page's [list] on an iPad window with its [buttons] directly under the
/// rows, as the Figma iPad masters put them (Delete Account, Ads Manager,
/// Campaign Detail): never pinned at the foot of a tall page with a band of
/// ground above them (C84). Once the rows need more room than the page has,
/// the list scrolls and the buttons stay at its foot. [list] shrink-wraps.
Widget youActionsUnder({
  required Widget list,
  required List<Widget> buttons,
  double side = AppSpaceTokens.s20,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: <Widget>[
    Flexible(child: list),
    SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: youInlineActions(buttons),
      ),
    ),
  ],
);

/// A task page (a campaign's review, payment, end, budget and the campaign
/// form) on an iPad window (C84): the page's own picture beside the page in
/// landscape (the media edge to edge on the left, the page in the side pane
/// of [AdaptiveMetrics.sidePaneWidth]) and as a band across the top in
/// portrait ([portraitMediaShare] of the height, folded away while the
/// keyboard is up) with the page on the margins under it. [child] is the
/// phone page itself; on a phone it is drawn alone.
class YouMediaScaffold extends StatelessWidget {
  const YouMediaScaffold({
    required this.media,
    required this.child,
    this.portraitMediaShare = 0.36,
    super.key,
  });

  final Widget media;
  final Widget child;
  final double portraitMediaShare;

  /// The media's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('you-media');

  @override
  Widget build(BuildContext context) {
    if (!isYouFormWide(context)) return child;
    final colors = context.appColors;
    final size = MediaQuery.sizeOf(context);
    final mediaBox = ColoredBox(
      key: mediaKey,
      color: colors.bgRaised,
      child: ClipRect(child: SizedBox.expand(child: media)),
    );
    final page = MediaQuery.of(context);
    if (AdaptiveMetrics.isLandscape(context.windowSize)) {
      final pane = AdaptiveMetrics.sidePaneWidth(context.windowSize.width);
      final width = pane < size.width / 2 ? pane : size.width / 2;
      return ColoredBox(
        color: colors.bgSurface,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: mediaBox),
            SizedBox(
              width: width,
              child: MediaQuery(
                data: page.copyWith(size: Size(width, size.height)),
                child: child,
              ),
            ),
          ],
        ),
      );
    }
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final band = keyboard
        ? 0.0
        : (size.height * portraitMediaShare).roundToDouble();
    final motion = context.appMotion;
    return ColoredBox(
      color: colors.bgSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AnimatedContainer(
            duration: context.reduceMotion ? Duration.zero : motion.base,
            curve: motion.standardEasing,
            height: band,
            child: mediaBox,
          ),
          Expanded(
            child: MediaQuery(
              data: page.copyWith(
                size: Size(size.width, size.height - band),
                padding: page.padding.copyWith(top: band > 0 ? 0 : null),
                viewPadding: page.viewPadding.copyWith(
                  top: band > 0 ? 0 : null,
                ),
              ),
              child: YouInset(child: child),
            ),
          ),
        ],
      ),
    );
  }
}

/// The pictures a You page's empty and error states stand beside on an iPad
/// window ([YouStatePicture]): the page's own subject, from the onboarding
/// set (the sample body of the vault, the feed of looks a campaign or a
/// profile fills).
abstract final class YouStatePictures {
  static const AssetImage body = AssetImage('assets/onboarding/body.jpg');
  static const AssetImage looks = AssetImage('assets/onboarding/feed.jpg');
}

/// A You page's Empty or Error state on an iPad window (C84), the family's
/// media recipe instead of a phone-size message alone in the region: the
/// page's [picture] fills the start of the region from edge to edge with the
/// state ([child]) centred in the pane beside it in landscape, or a band
/// across the top of the region with the state centred under it in
/// portrait. On a phone, and in the Settings detail pane, the state alone.
class YouStatePicture extends StatelessWidget {
  const YouStatePicture({
    required this.picture,
    required this.child,
    this.portraitShare = 0.5,
    super.key,
  });

  final ImageProvider<Object> picture;
  final Widget child;

  /// The share of the region's height the picture takes in portrait.
  final double portraitShare;

  /// The picture's box, for layout tests.
  @visibleForTesting
  static const Key pictureKey = ValueKey<String>('you-state-picture');

  @override
  Widget build(BuildContext context) {
    if (!isYouFormWide(context)) return child;
    final window = context.windowSize;
    final media = ClipRRect(
      key: pictureKey,
      borderRadius: BorderRadius.circular(context.appRadii.xl),
      child: FocusPhoto(image: picture),
    );
    final state = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: child,
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (AdaptiveMetrics.isLandscape(window)) {
          final pane = AdaptiveMetrics.sidePaneWidth(
            window.width,
          ).clamp(0.0, box.maxWidth / 2);
          return Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              0,
              AppSpaceTokens.s24,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: media),
                SizedBox(width: pane, child: state),
              ],
            ),
          );
        }
        final band = (box.maxHeight * portraitShare).roundToDouble();
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(height: band, child: media),
              Expanded(child: state),
            ],
          ),
        );
      },
    );
  }
}

/// A failed load on a You page: on an iPad window the message and its
/// Retry keep their designed width in the middle of the page (C84) instead
/// of a Retry stretched across the region.
class YouLoadFailed extends StatelessWidget {
  const YouLoadFailed({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    this.picture,
    super.key,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  /// The page's picture the failure stands beside on an iPad window
  /// ([YouStatePicture]).
  final ImageProvider<Object>? picture;

  @override
  Widget build(BuildContext context) {
    final failed = StateMessage.loadFailed(
      context,
      message: message,
      retryLabel: retryLabel,
      onRetry: onRetry,
    );
    if (!isYouWide(context)) return failed;
    final centred = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: failed,
      ),
    );
    final picture = this.picture;
    if (picture == null) return centred;
    return YouStatePicture(picture: picture, child: centred);
  }
}

/// [child] (a payment box or a card with its own button) as on a phone, or
/// at its designed width from the page's start on an iPad window (C84).
Widget youDesignedWidth(
  BuildContext context,
  Widget child, {
  double maxWidth = 375,
}) => isYouWide(context)
    ? Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      )
    : child;
