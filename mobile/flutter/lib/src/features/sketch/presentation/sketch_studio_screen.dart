import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/color_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/sketch/data/sketch_repository.dart';
import 'package:apparule/src/features/sketch/domain/garment_sketch.dart';
import 'package:apparule/src/features/sketch/presentation/sketch_canvas.dart';
import 'package:apparule/src/features/sketch/presentation/sketch_studio_view_model.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The pen colours: dark ink and soft hues from the design tokens. The
/// sketch is drawn on white paper in either theme.
final List<(String Function(AppLocalizations), Color)> kSketchPens =
    <(String Function(AppLocalizations), Color)>[
      ((l10n) => l10n.measureSketchInk, AppColorTokensLight.textPrimary),
      ((l10n) => l10n.measureSketchViolet, AppColorTokensLight.accentDefault),
      (
        (l10n) => l10n.measureSketchIndigoMist,
        AppColorTokensLight.garmentIndigo,
      ),
      ((l10n) => l10n.measureSketchRoseDust, AppColorTokensLight.garmentRose),
      ((l10n) => l10n.measureSketchSageMist, AppColorTokensLight.garmentSage),
      ((l10n) => l10n.measureSketchOrange, AppColorTokensLight.stateTight),
    ];

/// Sketch to 3D (designer tools): draw a dress or upload a sketch, name it,
/// and have it made into a 3D garment shoppers can try on. Below, the
/// designer's sketches with their status; a ready one previews in the Try On
/// stage and attaches to a post.
class SketchStudioScreen extends ConsumerStatefulWidget {
  const SketchStudioScreen({
    this.onBack,
    this.surfaceBuilder,
    super.key,
  });

  final VoidCallback? onBack;

  /// The 3D viewer's surface for the preview; tests draw a stand-in.
  final TryOnStageSurfaceBuilder? surfaceBuilder;

  @override
  ConsumerState<SketchStudioScreen> createState() => _SketchStudioScreenState();
}

class _SketchStudioScreenState extends ConsumerState<SketchStudioScreen> {
  static const Size _paper = Size(320, 400);
  static const double _paperAspect = 4 / 5;

  final SketchController _sketch = SketchController();
  final TextEditingController _title = TextEditingController();
  UploadSource? _uploaded;
  String? _wearer;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _sketch.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _sketch
      ..removeListener(_changed)
      ..dispose();
    _title.dispose();
    super.dispose();
  }

  void _back() {
    if (widget.onBack != null) return widget.onBack!();
    if (context.canPop()) {
      context.pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  Future<void> _pickUpload() async {
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _uploaded = UploadSource(picked.first.url);
      _error = null;
    });
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    final title = _title.text.trim();
    final hasDrawing = !_sketch.isEmpty;
    if (_uploaded == null && !hasDrawing) {
      return setState(() => _error = l10n.sketchNeedsDrawing);
    }
    if (title.isEmpty) return setState(() => _error = l10n.sketchNeedsName);
    setState(() {
      _error = null;
      _sending = true;
    });
    final UploadSource image;
    if (_uploaded != null) {
      image = _uploaded!;
    } else {
      final png = await _sketch.toPng(_paper);
      image = SketchPng(png);
    }
    if (!mounted) return;
    final sent = await runAction(
      context,
      () => ref
          .read(sketchStudioViewModelProvider.notifier)
          .submit(image: image, title: title, wearerHint: _wearer),
      failureText: l10n.sketchSubmitError,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (sent) {
      _sketch.clear();
      _title.clear();
      setState(() => _uploaded = null);
      showAppToast(context, l10n.sketchSubmitted, kind: ToastKind.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final list = ref.watch(sketchStudioViewModelProvider);
    return AppScreen(
      heading: l10n.sketchTitle,
      onBack: _back,
      backLabel: l10n.screenBackLabel,
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s20,
          vertical: AppSpaceTokens.s12,
        ),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.sketchDrawHeading,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
              ),
              AppIconButton(
                icon: AppIcons.undo,
                semanticLabel: l10n.sketchUndo,
                size: AppIconButtonSize.s,
                onPressed: _sketch.canUndo ? _sketch.undo : null,
              ),
              AppIconButton(
                icon: AppIcons.trash,
                semanticLabel: l10n.sketchClear,
                size: AppIconButtonSize.s,
                onPressed: _sketch.isEmpty ? null : _sketch.clear,
              ),
            ],
          ),
          Center(
            child: AspectRatio(
              aspectRatio: _paperAspect,
              child: SketchCanvas(
                controller: _sketch,
                semanticLabel: l10n.sketchCanvasLabel,
              ),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          _Tools(controller: _sketch),
          const SizedBox(height: AppSpaceTokens.s20),
          Text(
            l10n.sketchUploadHeading,
            style: type.bodyStrong.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Wrap(
            spacing: AppSpaceTokens.s12,
            runSpacing: AppSpaceTokens.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Button(
                label: l10n.sketchUpload,
                icon: AppIcons.image,
                kind: ButtonKind.secondary,
                onPressed: () => unawaited(_pickUpload()),
              ),
              if (_uploaded != null) ...<Widget>[
                Text(
                  l10n.sketchUploaded,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
                Button(
                  label: l10n.sketchRemoveUpload,
                  kind: ButtonKind.ghost,
                  onPressed: () => setState(() => _uploaded = null),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s20),
          AppTextField(
            label: l10n.sketchNameLabel,
            hintText: l10n.sketchNameHint,
            controller: _title,
            textCapitalization: TextCapitalization.words,
            maxLength: 80,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          Text(
            l10n.sketchWearerLabel,
            style: type.bodyStrong.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          AppSegmentedControl<String?>(
            segments: <(String?, String)>[
              (null, l10n.sketchWearerAny),
              ('female', l10n.sketchWearerFemale),
              ('male', l10n.sketchWearerMale),
            ],
            selected: _wearer,
            onChanged: (value) => setState(() => _wearer = value),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            Text(
              _error!,
              style: type.caption.copyWith(color: colors.stateDanger),
            ),
          ],
          const SizedBox(height: AppSpaceTokens.s16),
          Button(
            label: l10n.sketchSubmit,
            expand: true,
            loading: _sending,
            onPressed: _sending ? null : () => unawaited(_submit()),
          ),
          const SizedBox(height: AppSpaceTokens.s24),
          Text(
            l10n.sketchListHeading,
            style: type.bodyStrong.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          list.when(
            skipLoadingOnReload: true,
            loading: () => const _SketchRowBones(),
            error: (error, stackTrace) => StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alert,
              title: l10n.sketchLoadError,
              actionLabel: l10n.tryOnErrorCta,
              onAction: () => ref.invalidate(sketchStudioViewModelProvider),
            ),
            data: (sketches) => sketches.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpaceTokens.s16,
                    ),
                    child: Text(
                      l10n.sketchListEmpty,
                      style: type.body.copyWith(color: colors.textSecondary),
                    ),
                  )
                : Column(
                    children: <Widget>[
                      for (final sketch in sketches)
                        _SketchRow(
                          sketch: sketch,
                          onPressed: sketch.isReady
                              ? () => unawaited(_open(sketch))
                              : null,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(GarmentSketch sketch) async {
    final l10n = context.l10n;
    final attach = await Sheet.show<bool>(
      context,
      title: sketch.title,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: 360,
              child: TryOnBodyStage(
                glbUrl: sketch.glbUrl!,
                semanticLabel: l10n.sketchPreview,
                surfaceBuilder: widget.surfaceBuilder,
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s16),
            Button(
              label: l10n.sketchAttach,
              expand: true,
              onPressed: () => Navigator.of(sheet).pop(true),
            ),
          ],
        ),
      ),
    );
    if (attach != true || !mounted) return;
    await _choosePost(sketch);
  }

  Future<void> _choosePost(GarmentSketch sketch) async {
    final l10n = context.l10n;
    final postId = await Sheet.show<String>(
      context,
      title: l10n.sketchAttachHeading,
      child: const _PostPicker(),
    );
    if (postId == null || !mounted) return;
    final done = await runAction(
      context,
      () => ref
          .read(sketchStudioViewModelProvider.notifier)
          .attach(postId: postId, sketchId: sketch.id),
    );
    if (done && mounted) {
      showAppToast(context, l10n.sketchAttached, kind: ToastKind.success);
    }
  }
}

/// Pen colours and widths.
class _Tools extends StatelessWidget {
  const _Tools({required this.controller});

  final SketchController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final widths = <(double, String)>[
      (2, l10n.sketchWidthFine),
      (4, l10n.sketchWidthMedium),
      (8, l10n.sketchWidthBold),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        // Each swatch's 44 px tap slot keeps the circles 12 apart.
        Wrap(
          children: <Widget>[
            for (final (name, colour) in kSketchPens)
              AppSwatch.colour(
                color: colour,
                semanticLabel: l10n.sketchPenColour(name(l10n)),
                selected: controller.colour == colour,
                onPressed: () => controller.setColour(colour),
              ),
          ],
        ),
        AppSegmentedControl<double>(
          segments: widths,
          selected: controller.width,
          onChanged: controller.setWidth,
        ),
      ],
    );
  }
}

/// One sketch of the list: its preview, name and status.
class _SketchRow extends StatelessWidget {
  const _SketchRow({required this.sketch, required this.onPressed});

  final GarmentSketch sketch;
  final VoidCallback? onPressed;

  static const double thumb = 56;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final radii = context.appRadii;
    final (label, kind) = switch (sketch.status) {
      Garment3dStatus.queued => (l10n.sketchStatusQueued, AppBadgeKind.draft),
      Garment3dStatus.processing => (
        l10n.sketchStatusProcessing,
        AppBadgeKind.inReview,
      ),
      Garment3dStatus.ready => (l10n.sketchStatusReady, AppBadgeKind.fitsYou),
      Garment3dStatus.failed => (
        l10n.sketchStatusFailed,
        AppBadgeKind.rejected,
      ),
    };
    final preview = seedMediaImageOrNull(
      sketch.previewUrl,
      width: ImageWidth.card,
    );
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(radii.lg),
      semanticLabel: sketch.title,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(radii.md),
              child: SizedBox.square(
                dimension: thumb,
                child: preview == null
                    ? ColoredBox(color: colors.bgRaised)
                    : Image(image: preview, fit: BoxFit.cover),
              ),
            ),
            Expanded(
              child: Text(
                sketch.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            ),
            AppBadge(label: label, kind: kind),
          ],
        ),
      ),
    );
  }
}

/// The loading list: the rows' thumbnail, name and badge.
class _SketchRowBones extends StatelessWidget {
  const _SketchRowBones();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (var i = 0; i < 3; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
            child: Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Skeleton.block(
                  width: _SketchRow.thumb,
                  height: _SketchRow.thumb,
                  radius: 8,
                ),
                Expanded(child: Skeleton.block(width: 140, height: 14)),
                Skeleton.block(width: 72, height: 24, radius: 100),
              ],
            ),
          ),
      ],
    );
  }
}

/// The designer's posts, to choose the one a garment attaches to.
class _PostPicker extends ConsumerWidget {
  const _PostPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final radii = context.appRadii;
    final viewer = ref.watch(signedInViewerProvider).value;
    final username = viewer?.username;
    if (username == null) return const _SketchRowBones();
    final posts = ref.watch(_ownPostsProvider(username));
    return posts.when(
      loading: () => const _SketchRowBones(),
      error: (error, stackTrace) => StateMessage(
        kind: StateMessageKind.error,
        icon: AppIcons.alert,
        title: l10n.sketchLoadError,
        actionLabel: l10n.tryOnErrorCta,
        onAction: () => ref.invalidate(_ownPostsProvider(username)),
      ),
      data: (items) => items.isEmpty
          ? Text(
              l10n.sketchAttachEmpty,
              style: type.body.copyWith(color: colors.textSecondary),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final post in items)
                  AppTapArea(
                    onPressed: () => Navigator.of(context).pop(post.id),
                    radius: BorderRadius.circular(radii.lg),
                    semanticLabel: post.caption,
                    builder: (context, state) => Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpaceTokens.s8,
                      ),
                      child: Row(
                        spacing: AppSpaceTokens.s12,
                        children: <Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(radii.md),
                            child: SizedBox.square(
                              dimension: _SketchRow.thumb,
                              child: post.media.isEmpty
                                  ? ColoredBox(color: colors.bgRaised)
                                  : Image(
                                      image: seedMediaImage(
                                        post.media.first.url,
                                        width: ImageWidth.thumb,
                                        rungs: post.media.first.rungs,
                                      ),
                                      fit: BoxFit.cover,
                                    ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              post.caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type.body.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

final FutureProviderFamily<List<Post>, String> _ownPostsProvider =
    FutureProvider.autoDispose.family<List<Post>, String>(
      (ref, username) => ref.watch(postRepositoryProvider).postsBy(username),
    );
