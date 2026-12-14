import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in viewer's own avatar left of a comment composer.
class ViewerComposerAvatar extends ConsumerWidget {
  const ViewerComposerAvatar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(signedInViewerProvider).value;
    return AppComposerAvatar(
      image: seedMediaImageOrNull(viewer?.avatarUrl, width: ImageWidth.avatar),
      name: viewer?.displayName,
    );
  }
}
