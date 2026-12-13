import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/unfollow_confirm_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The one follow change every follow surface makes: following goes ahead at
/// once, unfollowing asks first (MI-7), both through
/// FollowGraphController's optimistic overlay and `runAction`'s rollback and
/// toast.
Future<void> toggleFollow(
  BuildContext context,
  WidgetRef ref, {
  required String username,
  required bool follows,
  ImageProvider<Object>? image,
}) async {
  final controller = ref.read(followGraphControllerProvider.notifier);
  if (!follows) {
    await runAction(
      context,
      () => controller.setFollow(username, follow: true),
    );
    return;
  }
  final confirmed = await showUnfollowConfirmSheet(
    context,
    username: username,
    image: image,
  );
  if (confirmed && context.mounted) {
    await runAction(
      context,
      () => controller.setFollow(username, follow: false),
    );
  }
}

/// FollowControl — a [FollowChip] that follows [username] through
/// [toggleFollow]: [followLabel] until the viewer follows, then Following.
class FollowControl extends ConsumerWidget {
  const FollowControl({
    required this.username,
    required this.followLabel,
    this.image,
    super.key,
  });

  final String username;
  final String followLabel;
  final ImageProvider<Object>? image;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follows =
        ref.watch(followGraphControllerProvider)[username] ??
        ref.watch(viewerFollowingSetProvider).value?.contains(username) ??
        false;
    return FollowChip(
      key: ValueKey<bool>(follows),
      label: follows ? context.l10n.exploreFollowing : followLabel,
      following: follows,
      onPressed: () => unawaited(
        toggleFollow(
          context,
          ref,
          username: username,
          follows: follows,
          image: image,
        ),
      ),
    );
  }
}
