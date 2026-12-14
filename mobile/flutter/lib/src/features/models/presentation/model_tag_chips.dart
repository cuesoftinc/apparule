import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/model_tag_step.dart'
    show showModelTagPicker;
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The models tagged in [post]: the viewer's own change if there is one, else
/// the tags the post arrived with.
List<ModelRef> modelTagsOf(WidgetRef ref, Post post) =>
    ref.watch(modelTagOverridesProvider.select((all) => all[post.id])) ??
    post.modelTags;

/// Edit Tags on a published look the viewer authored: the Tag Models sheet
/// opens with the current tags, Done saves the set (replacing it) and the
/// post's chips follow.
Future<void> editPostModelTags(
  BuildContext context,
  WidgetRef ref,
  Post post,
) async {
  final l10n = context.l10n;
  final picked = await showModelTagPicker(
    context,
    initial: modelTagsOf(ref, post),
  );
  if (picked == null || !context.mounted) return;
  var saved = picked;
  final ok = await runAction(context, () async {
    final result = await ref.read(modelsRepositoryProvider).setPostModelTags(
      post.id,
      <String>[for (final model in picked) model.username],
    );
    if (result.isNotEmpty || picked.isEmpty) saved = result;
  }, failureText: l10n.modelTagsEditFailed);
  if (!ok) return;
  ref.read(modelTagOverridesProvider.notifier).set(post.id, saved);
  if (context.mounted) {
    showAppToast(context, l10n.modelTagsSavedToast, kind: ToastKind.success);
  }
}

/// The models tagged in [post] as chips that open /models/:username, with
/// Remove My Tag for a tagged model. Draws nothing when none are tagged.
class ModelTagChips extends ConsumerWidget {
  const ModelTagChips({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = modelTagsOf(ref, post);
    if (tags.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final viewer = ref.watch(signedInViewerProvider).value;
    final mine = viewer == null
        ? null
        : tags.where((tag) => viewer.owns(tag.username)).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s4,
        AppSpaceTokens.s16,
        AppSpaceTokens.s8,
      ),
      child: Wrap(
        spacing: AppSpaceTokens.s8,
        runSpacing: AppSpaceTokens.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            l10n.modelTagsLabel,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          for (final tag in tags) _Chip(tag: tag),
          if (mine != null)
            AppTapArea(
              onPressed: () => unawaited(_removeMine(context, ref, tags)),
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: l10n.modelTagRemoveMine,
              builder: (context, state) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s8,
                  vertical: AppSpaceTokens.s6,
                ),
                child: Text(
                  l10n.modelTagRemoveMine,
                  style: type.label.copyWith(color: colors.accentDefault),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _removeMine(
    BuildContext context,
    WidgetRef ref,
    List<ModelRef> tags,
  ) async {
    final viewer = ref.read(signedInViewerProvider).value;
    if (viewer == null) return;
    final l10n = context.l10n;
    final ok = await runAction(
      context,
      () => ref.read(modelsRepositoryProvider).removeMyTag(post.id),
    );
    if (!ok) return;
    ref.read(modelTagOverridesProvider.notifier).set(post.id, <ModelRef>[
      for (final tag in tags)
        if (!viewer.owns(tag.username)) tag,
    ]);
    if (context.mounted) {
      showAppToast(context, l10n.modelTagRemovedToast);
    }
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.tag});

  final ModelRef tag;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: () =>
          unawaited(ModelRoute(username: tag.username).push<void>(context)),
      radius: radius,
      semanticLabel: tag.displayName,
      builder: (context, state) => Container(
        height: 32,
        padding: const EdgeInsetsDirectional.only(end: AppSpaceTokens.s12),
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: radius,
          border: Border.all(color: colors.lineStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Avatar(
              name: tag.displayName,
              size: AvatarSize.xs,
              image: seedMediaImageOrNull(
                tag.avatarUrl,
                width: ImageWidth.avatar,
              ),
            ),
            Text(
              tag.displayName,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconTokens.tiny,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
