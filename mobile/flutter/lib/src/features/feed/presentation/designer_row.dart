import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/profile/presentation/follow_control.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A designer as a [PersonRow]: Discover's designer results and Home's
/// suggested designers. The row opens the profile; the chip carries the
/// MI-7 morph, optimistic through FollowGraphController's overlay (D02/D19),
/// with unfollow behind the confirm sheet.
class DesignerRow extends ConsumerWidget {
  const DesignerRow({required this.designer, super.key});

  final DesignerSummary designer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final follows =
        ref.watch(followGraphControllerProvider)[designer.username] ??
        designer.viewerFollows;
    final image = seedMediaImageOrNull(
      designer.avatarUrl,
      width: ImageWidth.avatar,
    );
    // The iPad lays the rows out as cards in columns: the name and the
    // caption take two lines there, so a studio name is not cut short.
    final lines = context.windowClass.isCompact ? 1 : 2;
    return PersonRow(
      name: designer.displayName,
      meta: designer.locality,
      nameLines: lines,
      metaLines: lines,
      image: image,
      verified: designer.verified,
      following: follows,
      followLabel: l10n.exploreFollow,
      followingLabel: l10n.exploreFollowing,
      onPressed: () =>
          PublicProfileRoute(username: designer.username).push<void>(context),
      onFollowTap: () => unawaited(
        toggleFollow(
          context,
          ref,
          username: designer.username,
          follows: follows,
          image: image,
        ),
      ),
    );
  }
}
