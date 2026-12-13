import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/menu_card.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/feed/presentation/look_sheet.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The sheets the feed-posts area owns. Each signature is final; the body
/// is a plain Sheet until that area builds it (Create Menu: the Story, Look
/// and Reel items are live).

/// Create Menu (Figma 539:51463): Story for everyone, Look and Reel for a
/// designer. On medium and expanded windows it is the 320 wide card of the
/// iPad frames, centred over a clear scrim, and the plus opens it.
Future<void> showCreateMenu(BuildContext context) {
  final card = !context.windowClass.isCompact;
  Widget rows(BuildContext sheet, WidgetRef ref) {
    final viewer = ref.watch(signedInViewerProvider).value;
    final designer = viewer?.isDesigner ?? false;
    // Until the server answers this session, the menu says only that.
    final pending = capabilityMenuPending(
      ref.watch(capabilitiesProvider),
      rows: designer ? 5 : 1,
    );
    if (pending != null) return pending;
    // A row is drawn only where the deployment can take what it makes, and
    // Go Live only for an account the API lets host (an adult designer).
    final photos = ref.capabilityAllows(Capability.uploadsImages);
    final reels = ref.capabilityAllows(Capability.reels);
    final live =
        ref.capabilityAllows(Capability.live) &&
        (ref.watch(hostAccessProvider)?.live ?? false);
    void go(GoRouteData route) {
      Navigator.of(sheet).pop();
      if (context.mounted) unawaited(route.push<void>(context));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (photos)
          MenuItem(
            icon: AppIcons.camera,
            label: context.l10n.storyModeStory,
            detail: card ? null : context.l10n.miscShareStoryDetail,
            dense: card,
            onPressed: () => go(const StoryCreatorRoute()),
          ),
        if (designer) ...<Widget>[
          if (photos)
            MenuItem(
              icon: AppIcons.tryOn,
              label: context.l10n.copy072,
              detail: card ? null : context.l10n.miscSharePostDetail,
              dense: card,
              onPressed: () => go(const ComposerRoute()),
            ),
          if (photos)
            MenuItem(
              icon: AppIcons.sparkles,
              label: context.l10n.sketchTitle,
              detail: card ? null : context.l10n.sketchSettingsMeta,
              dense: card,
              onPressed: () => go(const SketchStudioRoute()),
            ),
          if (reels)
            MenuItem(
              icon: AppIcons.reels,
              label: context.l10n.storyModeReel,
              detail: card ? null : context.l10n.miscShareReelDetail,
              dense: card,
              onPressed: () => go(const ReelRecordRoute()),
            ),
        ],
        if (live)
          MenuItem(
            icon: AppIcons.radio,
            label: context.l10n.studioGoLive,
            detail: card ? null : context.l10n.copy068,
            dense: card,
            onPressed: () => go(const GoLiveRoute()),
          ),
        // Nothing here can be made on this deployment: say so, not an
        // empty sheet.
        if (!photos && !live && (!designer || !reels))
          const CapabilityUnavailable(
            capability: Capability.uploadsImages,
            surface: CapabilitySurface.sheet,
          ),
      ],
    );
  }

  if (card) {
    return showMenuCard<void>(
      context,
      child: Consumer(builder: (sheet, ref, _) => rows(sheet, ref)),
    );
  }
  return Sheet.show<void>(
    context,
    title: context.l10n.createChooserTitle,
    child: Consumer(builder: (sheet, ref, _) => rows(sheet, ref)),
  );
}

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
