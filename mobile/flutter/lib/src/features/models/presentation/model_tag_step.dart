import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The composer's Tag Models step: the chosen models as removable chips (up
/// to [maxModelTags]) and Add Models, which searches models by username.
class ModelTagStep extends ConsumerWidget {
  const ModelTagStep({
    required this.tagged,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final List<ModelRef> tagged;
  final ValueChanged<List<ModelRef>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Text(
          l10n.modelTagsTitle,
          style: type.label.copyWith(color: colors.textPrimary),
        ),
        Text(
          l10n.modelTagsMeta,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        if (tagged.isNotEmpty)
          ChipRow.recipient(
            people: <(String, ImageProvider<Object>?)>[
              for (final model in tagged)
                (
                  model.displayName,
                  seedMediaImageOrNull(
                    model.avatarUrl,
                    width: ImageWidth.avatar,
                  ),
                ),
            ],
            onRemove: (index) {
              if (!enabled) return;
              onChanged(<ModelRef>[
                for (final (i, model) in tagged.indexed)
                  if (i != index) model,
              ]);
            },
          ),
        if (tagged.length < maxModelTags)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppChip(
              label: l10n.modelTagsAdd,
              onPressed: enabled ? () => unawaited(_open(context, ref)) : null,
            ),
          )
        else
          Text(
            l10n.modelTagsLimit,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
      ],
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final picked = await showModelTagPicker(context, initial: tagged);
    if (picked != null) onChanged(picked);
  }
}

/// Opens the model search sheet with [initial] chosen; resolves to the chosen
/// models on Done, or null when dismissed.
Future<List<ModelRef>?> showModelTagPicker(
  BuildContext context, {
  required List<ModelRef> initial,
}) => Sheet.show<List<ModelRef>>(
  context,
  title: context.l10n.modelTagsTitle,
  child: _ModelPicker(initial: initial),
);

class _ModelPicker extends ConsumerStatefulWidget {
  const _ModelPicker({required this.initial});

  final List<ModelRef> initial;

  @override
  ConsumerState<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends ConsumerState<_ModelPicker> {
  final TextEditingController _search = TextEditingController();
  late List<ModelRef> _chosen = <ModelRef>[...widget.initial];
  List<ModelSummary> _results = const <ModelSummary>[];
  bool _searched = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_find(''));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _find(String query) async {
    final token = ++_token;
    final found = await ref
        .read(modelsRepositoryProvider)
        .models(query: query.trim());
    if (!mounted || token != _token) return;
    setState(() {
      _results = found;
      _searched = true;
    });
  }

  bool _has(ModelRef model) =>
      _chosen.any((chosen) => chosen.username == model.username);

  void _toggle(ModelRef model) => setState(() {
    if (_has(model)) {
      _chosen = <ModelRef>[
        for (final chosen in _chosen)
          if (chosen.username != model.username) chosen,
      ];
    } else if (_chosen.length < maxModelTags) {
      _chosen = <ModelRef>[..._chosen, model];
    }
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        SearchField(
          controller: _search,
          hint: l10n.modelTagsSearchHint,
          onChanged: (value) => unawaited(_find(value)),
        ),
        if (_searched && _results.isEmpty)
          Text(
            l10n.modelTagsNoMatch,
            style: type.body.copyWith(color: colors.textSecondary),
          ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              for (final model in _results)
                PersonRow(
                  name: model.person.displayName,
                  meta: '@${model.person.username}',
                  image: seedMediaImageOrNull(
                    model.person.avatarUrl,
                    width: ImageWidth.avatar,
                  ),
                  followLabel: l10n.modelPortfolioAdd,
                  followingLabel: l10n.modelTagsAdded,
                  following: _has(model.person),
                  onPressed: () => _toggle(model.person),
                  onFollowTap: () => _toggle(model.person),
                ),
            ],
          ),
        ),
        Button(
          label: l10n.modelTagsDone,
          expand: true,
          onPressed: () => Navigator.of(context).pop(_chosen),
        ),
      ],
    );
  }
}
