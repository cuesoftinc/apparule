import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the author of [post] for a photo of the front when every picture shows
/// only the back of the garment (`front_photo_wanted`): the 3D garment reader
/// refused to draw a back as a front, so the post has no Try On. A photo of a
/// post cannot be swapped, so the card says to post it again. Draws nothing for
/// anyone else.
class FrontPhotoPrompt extends ConsumerWidget {
  const FrontPhotoPrompt({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(signedInViewerProvider).value;
    if (!post.frontPhotoWanted ||
        viewer == null ||
        !viewer.owns(post.designer.username)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s4,
        AppSpaceTokens.s16,
        AppSpaceTokens.s8,
      ),
      child: Text(
        context.l10n.frontPhotoWanted,
        style: context.appType.caption.copyWith(
          color: context.appColors.textSecondary,
        ),
      ),
    );
  }
}
