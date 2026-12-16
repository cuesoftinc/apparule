import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/garment_length.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The posts whose garment length was set this session, so the prompt leaves
/// at once without waiting for the feed to be read again.
final garmentLengthSetProvider =
    NotifierProvider<GarmentLengthSet, Set<String>>(GarmentLengthSet.new);

class GarmentLengthSet extends Notifier<Set<String>> {
  @override
  Set<String> build() => const <String>{};

  void add(String postId) => state = <String>{...state, postId};
}

/// Asks the author of [post] for the garment length when the 3D garment's
/// reader saw the photo cut off the hem (`garment_length_wanted`): a card
/// under the post with one action that opens a sheet with the one field.
/// Draws nothing for anyone else, or once the length is set.
class GarmentLengthPrompt extends ConsumerWidget {
  const GarmentLengthPrompt({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(signedInViewerProvider).value;
    final set = ref.watch(garmentLengthSetProvider).contains(post.id);
    if (!post.garmentLengthWanted ||
        set ||
        viewer == null ||
        !viewer.owns(post.designer.username)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s4,
        AppSpaceTokens.s16,
        AppSpaceTokens.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Text(
            l10n.garmentLengthWanted,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          Button(
            label: l10n.garmentLengthAdd,
            kind: ButtonKind.secondary,
            onPressed: () => unawaited(showGarmentLengthSheet(context, post)),
          ),
        ],
      ),
    );
  }
}

/// The sheet with the one field; Save sends `PATCH /posts/{id}`.
Future<void> showGarmentLengthSheet(BuildContext context, Post post) =>
    Sheet.show<void>(
      context,
      title: context.l10n.garmentLengthLabel,
      child: _GarmentLengthForm(post: post),
    );

class _GarmentLengthForm extends ConsumerStatefulWidget {
  const _GarmentLengthForm({required this.post});

  final Post post;

  @override
  ConsumerState<_GarmentLengthForm> createState() => _GarmentLengthFormState();
}

class _GarmentLengthFormState extends ConsumerState<_GarmentLengthForm> {
  final TextEditingController _length = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _length.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _length.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cm = parseGarmentLengthCm(_length.text);
    if (cm == null || _busy) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () =>
          ref.read(postRepositoryProvider).setGarmentLength(widget.post.id, cm),
      failureText: l10n.garmentLengthSaveFailed,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    ref.read(garmentLengthSetProvider.notifier).add(widget.post.id);
    navigator.pop();
    if (messenger != null) {
      showAppToastOn(
        messenger,
        l10n.garmentLengthSavedToast,
        kind: ToastKind.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final invalid = garmentLengthInvalid(_length.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        AppTextField(
          controller: _length,
          label: l10n.garmentLengthLabel,
          hintText: '140',
          unit: 'cm',
          autofocus: true,
          maxLength: 5,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
          ],
          helperText: l10n.garmentLengthOptional,
          invalid: invalid,
          errorText: invalid ? l10n.garmentLengthInvalid : null,
        ),
        Button(
          label: l10n.garmentLengthSave,
          expand: true,
          loading: _busy,
          onPressed: parseGarmentLengthCm(_length.text) == null || _busy
              ? null
              : () => unawaited(_save()),
        ),
      ],
    );
  }
}
