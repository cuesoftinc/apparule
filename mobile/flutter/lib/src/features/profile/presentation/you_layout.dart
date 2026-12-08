import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/header.dart';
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
  static const double partInset = AppSpaceTokens.s16;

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

  /// The side inset the page's own parts already carry (16, or 20 on the
  /// measurement pages).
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
            youLine(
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
Widget youLine(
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

/// A long list in the columns of [YouColumns], built line by line as it
/// scrolls. On a phone it is the plain list.
class YouColumnList extends StatelessWidget {
  const YouColumnList({
    required this.itemCount,
    required this.itemBuilder,
    this.padding,
    this.minColumn = 300,
    this.maxColumns = 3,
    this.gap = AppSpaceTokens.s24,
    super.key,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsetsGeometry? padding;
  final double minColumn;
  final int maxColumns;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final resolved = padding?.resolve(Directionality.of(context));
      final inner = constraints.maxWidth - (resolved?.horizontal ?? 0);
      final columns = YouMetrics.columnsFor(
        inner,
        min: YouMetrics.scaledMin(context, minColumn),
        max: maxColumns,
      );
      final lines = (itemCount / columns).ceil();
      return ListView.builder(
        padding: padding,
        itemCount: columns == 1 ? itemCount : lines,
        itemBuilder: (context, line) => columns == 1
            ? itemBuilder(context, line)
            : youLine(
                <Widget>[
                  for (
                    var j = line * columns;
                    j < (line + 1) * columns && j < itemCount;
                    j++
                  )
                    itemBuilder(context, j),
                ],
                columns: columns,
                gap: gap,
              ),
      );
    },
  );
}

/// A You page form on an iPad window (C84), the family's [AdaptiveFormPage]:
/// a picture that belongs to the form ([media]: the account's photo, the
/// campaign's creative, the designer photo) beside the form in landscape
/// and as a band above it in portrait, the bar with [title] and Back, the
/// [lead] (an AppPageLead or [YouLead]) beside the [fields], and the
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
    actions: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: actions,
    ),
  );
}

/// A lead with a heading over an optional line, for the forms whose phone
/// page has no lead line (16 px sides, as AppPageLead).
class YouLead extends StatelessWidget {
  const YouLead({required this.heading, this.line, super.key});

  final String heading;
  final String? line;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s4,
        AppSpaceTokens.s16,
        AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s4,
        children: <Widget>[
          Text(
            heading,
            style: type.heading.copyWith(color: colors.textPrimary),
          ),
          if (line != null)
            Text(
              line!,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
        ],
      ),
    );
  }
}

/// A picture that fills its box around its centre (a face stays in a wide
/// band), or the Raised fill while it is missing (the box under it draws
/// the fill).
class YouCoverImage extends StatelessWidget {
  const YouCoverImage({required this.image, super.key});

  final ImageProvider<Object>? image;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    if (image == null) return const SizedBox.expand();
    return Image(
      image: image,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => const SizedBox.expand(),
    );
  }
}

/// The designer photo of the first-run Sell Made to Measure page, the
/// picture of the designer forms.
const String youDesignerPhoto = 'assets/onboarding/designers.jpg';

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

/// The account the page acts on, as the picture of an account form (Edit
/// Profile, Delete Account): the profile photo large and round, the name and
/// the @handle, centred on the Raised fill, so the page never blows a small
/// avatar up into a full-bleed photo.
class YouAccountMedia extends StatelessWidget {
  const YouAccountMedia({
    required this.name,
    required this.username,
    required this.image,
    super.key,
  });

  final String name;
  final String username;
  final ImageProvider<Object>? image;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return ColoredBox(
      color: colors.bgRaised,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpaceTokens.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              SizedBox.square(
                dimension: 160,
                child: FittedBox(
                  child: Avatar(name: name, size: AvatarSize.s96, image: image),
                ),
              ),
              Text(
                name,
                textAlign: TextAlign.center,
                style: type.title.copyWith(color: colors.textPrimary),
              ),
              Text(
                '@$username',
                textAlign: TextAlign.center,
                style: type.body.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
