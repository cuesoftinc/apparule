import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The sheets the feed-posts area owns. Each signature is final; the body
/// is a plain Sheet until that area builds it (Create Menu: the Story, Look
/// and Reel items are live).

/// Create Menu (Figma 539:51463): Story for everyone, Look and Reel for a
/// designer. Opened by the plus in the Home and Reels headers.
Future<void> showCreateMenu(BuildContext context) => Sheet.show<void>(
  context,
  title: 'Create',
  child: Consumer(
    builder: (context, ref, _) {
      final designer = ref.watch(viewerPersonaProvider).isDesigner;
      void go(GoRouteData route) {
        Navigator.of(context).pop();
        route.go(context);
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          MenuItem(
            icon: AppIcons.camera,
            label: 'Story',
            detail: 'Shared for 24 hours',
            onPressed: () => go(const StoryCreatorRoute()),
          ),
          if (designer) ...<Widget>[
            MenuItem(
              icon: AppIcons.tryOn,
              label: 'Look',
              detail: 'Post a look for sale',
              onPressed: () => go(const ComposerRoute()),
            ),
            MenuItem(
              icon: AppIcons.reels,
              label: 'Reel',
              detail: 'Up to 90 seconds',
              onPressed: () => go(const ReelRecordRoute()),
            ),
          ],
        ],
      );
    },
  ),
);

/// Repost Sheet (Figma 547:53228): repost, or remove a repost, of the post
/// or Reel [subjectId].
Future<void> showRepostSheet(
  BuildContext context, {
  required String subjectId,
}) => Sheet.show<void>(
  context,
  title: 'Repost',
  child: const SizedBox(height: 120),
);

/// Look Sheet (Figma 539:39449): the look behind [postId] with Try On.
Future<void> showLookSheet(BuildContext context, {required String postId}) =>
    Sheet.show<void>(
      context,
      title: 'Look',
      child: const SizedBox(height: 160),
    );

/// Ad Menu (Figma 520:51464): the options on a sponsored post or story.
Future<void> showAdMenuSheet(
  BuildContext context, {
  required String campaignId,
}) =>
    Sheet.show<void>(context, title: 'Ad', child: const SizedBox(height: 160));

/// Ad Why (Figma 314:1652): why this ad is shown to the viewer.
Future<void> showAdWhySheet(
  BuildContext context, {
  required String campaignId,
}) => Sheet.show<void>(
  context,
  title: 'Why You See This Ad',
  child: const SizedBox(height: 160),
);
