import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/feed/presentation/composer_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The composer's Category and Tags step (R120): the audience as one choice
/// of Women, Men or Unisex, and the tags as chips the poster removes with a
/// tap, with Add Tag opening the vocabulary. The picture's suggestion fills
/// it in; while that runs the same rows show as placeholders, and a
/// suggestion that fails or finds nothing leaves the rows empty to fill by
/// hand, with no error.
class ComposerTagsStep extends ConsumerWidget {
  const ComposerTagsStep({this.enabled = true, super.key});

  /// False while the publish is in flight.
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final tags = ref.watch(composerTagsProvider);
    final notifier = ref.read(composerTagsProvider.notifier);
    final loading = tags.status == TagSuggestionStatus.loading;

    Widget pills(List<double> widths) => Wrap(
      spacing: AppSpaceTokens.s8,
      runSpacing: AppSpaceTokens.s8,
      children: <Widget>[
        for (final width in widths)
          Skeleton.block(width: width, height: 32, radius: 16),
      ],
    );

    return Semantics(
      container: true,
      liveRegion: loading,
      label: loading ? l10n.composerTagsSuggesting : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Text(
            l10n.composerTagsTitle,
            style: type.label.copyWith(color: colors.textPrimary),
          ),
          Text(
            l10n.composerTagsMeta,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          Text(
            l10n.composerAudienceLabel,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          if (loading)
            pills(const <double>[88, 64, 80])
          else
            Wrap(
              spacing: AppSpaceTokens.s8,
              runSpacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final audience in PostAudience.values)
                  AppChip(
                    label: postTagLabel(l10n, audience.word),
                    selected: tags.audience == audience,
                    onPressed: enabled
                        ? () => notifier.setAudience(audience)
                        : null,
                  ),
              ],
            ),
          Text(
            l10n.composerTagsLabel,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          if (loading)
            pills(const <double>[72, 96, 60, 84])
          else
            Wrap(
              spacing: AppSpaceTokens.s8,
              runSpacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final tag in tags.tags)
                  AppChip(
                    label: postTagLabel(l10n, tag),
                    selected: true,
                    onPressed: enabled ? () => notifier.removeTag(tag) : null,
                  ),
                AppChip(
                  label: l10n.composerTagsAdd,
                  onPressed: enabled
                      ? () => Sheet.show<void>(
                          context,
                          title: l10n.composerTagsAddTitle,
                          child: const _TagPicker(),
                        )
                      : null,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The vocabulary by group, each word a chip that is lit while the post
/// carries it.
class _TagPicker extends ConsumerWidget {
  const _TagPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final tags = ref.watch(composerTagsProvider);
    final notifier = ref.read(composerTagsProvider.notifier);
    final groups = <(String, List<String>)>[
      (l10n.composerTagGroupGarment, tags.vocabulary.garment),
      (l10n.composerTagGroupOccasion, tags.vocabulary.occasion),
      (l10n.composerTagGroupFabric, tags.vocabulary.fabric),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        for (final (title, words) in groups)
          if (words.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Text(
                  title,
                  style: type.label.copyWith(color: colors.textPrimary),
                ),
                Wrap(
                  spacing: AppSpaceTokens.s8,
                  runSpacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    for (final word in words)
                      AppChip(
                        label: postTagLabel(l10n, word),
                        selected: tags.tags.contains(word),
                        onPressed: () => tags.tags.contains(word)
                            ? notifier.removeTag(word)
                            : notifier.addTag(word),
                      ),
                  ],
                ),
              ],
            ),
        Button(
          label: l10n.composerTagsDone,
          expand: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
