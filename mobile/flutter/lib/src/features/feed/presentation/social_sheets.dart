import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/feed/presentation/look_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// The sheets the feed-posts area owns. Each signature is final. Create
/// lives in one place, `showCreateChooser` (create_chooser.dart), for the
/// phone sheet and the iPad's rail and profile plus alike.

/// Repost Sheet (Figma 547:53228): the 360 wide card of medium and expanded
/// windows with one row, Repost to Your Profile, or Remove Repost while
/// [reposted]. Completes with true when the row is tapped; phones repost
/// with the button itself and never open it.
Future<bool> showRepostSheet(
  BuildContext context, {
  required String subjectId,
  bool reposted = false,
}) async {
  final l10n = context.l10n;
  final chosen = await Sheet.show<bool>(
    context,
    title: l10n.reelsRepost,
    glass: true,
    cardWidth: 360,
    compactHead: true,
    bodyPadding: EdgeInsets.zero,
    child: Builder(
      builder: (sheet) => MenuItem(
        icon: AppIcons.repost,
        label: reposted ? l10n.repostSheetRemove : l10n.repostSheetAdd,
        dense: true,
        onPressed: () => Navigator.of(sheet).pop(true),
      ),
    ),
  );
  return chosen ?? false;
}

/// Look Sheet (Figma 539:39449): the look behind [postId] with Request This
/// Look and Try On, a bottom sheet on phones and the card of medium and
/// expanded windows. [title] is the look's name where the caller has it;
/// [tryOn] makes Try On the primary button.
Future<void> showLookSheet(
  BuildContext context, {
  required String postId,
  String? title,
  bool tryOn = false,
}) => Sheet.showBuilt<void>(
  context,
  (_) => LookSheet(postId: postId, outer: context, title: title, tryOn: tryOn),
);

/// Ad Menu (Figma 520:51464): the options on a sponsored post or story.
/// [campaignId] is the serve id the engine issued with the card.
Future<void> showAdMenuSheet(
  BuildContext context, {
  required String campaignId,
  ServedAd? ad,
  VoidCallback? onHidden,
}) => showAdMenu(context, serveId: campaignId, ad: ad, onHidden: onHidden);

/// Ad Why (Figma 314:1652): why this ad is shown to the viewer.
Future<void> showAdWhySheet(
  BuildContext context, {
  required String campaignId,
  ServedAd? ad,
  VoidCallback? onHidden,
}) => showAdWhy(context, serveId: campaignId, ad: ad, onHidden: onHidden);
