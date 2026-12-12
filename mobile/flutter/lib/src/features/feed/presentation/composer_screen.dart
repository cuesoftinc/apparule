import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_bar.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/creator_layouts.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/core/ui/floating_bar_host.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show photoGridDelegate;
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/composer_tags_step.dart';
import 'package:apparule/src/features/feed/presentation/composer_view_model.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/model_tag_step.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// C15 — the designer post composer (M-11; canvas 551:2866 empty /
/// 551:4152 ready / 552:2 uploading): centered "New post" bar, the
/// media grid (device picker behind the `MediaPickerService` seam;
/// remove dots; dashed add affordances), the required caption, the
/// snapshot-attach toggle (default ON — the M-11 differentiator: posts
/// carry the fit data this look was tailored for; drawn and sent only
/// where the server reports that posts accept a snapshot), and the Post CTA
/// (disabled until ≥1 photo AND a caption; loading while the publish is
/// in flight, every input locked behind null handlers).
///
/// The ratified v1 contract mirrors web B5's media picker (≤10,
/// JPEG/PNG/WebP, ≤10 MB) + caption; base price / turnaround stay
/// web-B5-only. Under the caption sits Category and Tags (R120): the
/// audience and tags suggested from the photos, which the poster edits
/// before publishing; they go out as `style_tags`, the audience first, and a
/// suggestion that fails never holds the post back. Publish routes through
/// `EngagementActions.createPost` (CLASS 1) inside `runAction`
/// (CLASS 4): a failed publish toasts and KEEPS the draft — media,
/// caption and toggle all survive for the retry.
///
/// The upload gate (docs/flows/upload-gate.md) can refuse a photo at
/// publish: that tile reads "Not accepted", its card below the grid gives
/// the gateway's own sentence and, for an unsure photo, an Ask for Review
/// action that sends it to our team. Post stays disarmed until the
/// refused photo is removed.
class ComposerScreen extends ConsumerStatefulWidget {
  const ComposerScreen({
    this.initialMedia = const <PickedMedia>[],
    this.initialCaption = '',
    this.debugUploading = false,
    super.key,
  });

  /// Golden-scenario seams: the draft state is screen-local (no
  /// repository holds an unpublished draft), so the ready/uploading
  /// canvas cells pre-arrange it here. Runtime entries pass nothing.
  final List<PickedMedia> initialMedia;
  final String initialCaption;

  /// Renders the publish-in-flight chrome statically (per-tile
  /// "Uploading…" strips + loading CTA + locked inputs) — the state is
  /// otherwise transient behind the CTA tap.
  final bool debugUploading;

  /// The ratified media contract (pages.md B5, decided — mirrored to
  /// C15): ≤10 items, JPEG/PNG/WebP, ≤10 MB each.
  static const int maxPhotos = 10;
  static const int maxBytes = 10 * 1024 * 1024;
  static const Set<String> allowedTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/webp',
  };

  @override
  ConsumerState<ComposerScreen> createState() => _ComposerScreenState();
}

/// Where an Ask for Review request stands for one refused photo.
enum _Review { idle, asking, sent, failed }

/// A photo the gate refused, and its Ask for Review request.
class _Refused {
  _Refused(this.refusal);

  final MediaRefusal refusal;
  _Review review = _Review.idle;
}

class _ComposerScreenState extends ConsumerState<ComposerScreen> {
  final TextEditingController _caption = TextEditingController();
  final List<PickedMedia> _media = <PickedMedia>[];

  /// Refused photos, by the picked item (a removed photo leaves with it).
  final Map<PickedMedia, _Refused> _refusals = <PickedMedia, _Refused>{};
  bool _attachSnapshot = true;
  bool _posting = false;
  List<ModelRef> _taggedModels = const <ModelRef>[];

  @override
  void initState() {
    super.initState();
    _media.addAll(widget.initialMedia);
    _caption.text = widget.initialCaption;
    _posting = widget.debugUploading;
    if (_media.isNotEmpty) {
      // Reads the draft's tags once the first frame is up: a provider is not
      // changed while the tree builds.
      WidgetsBinding.instance.addPostFrameCallback((_) => _suggestTags());
    }
    // The Post gate re-evaluates per keystroke (caption required —
    // the D54 idiom; nothing writes the controller during build, so
    // no deferral is needed).
    _caption.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  /// Reads the suggested audience and tags for the picked photos: once each
  /// time the set changes, never on a caption keystroke.
  void _suggestTags() {
    if (!mounted) return;
    unawaited(
      ref
          .read(composerTagsProvider.notifier)
          .suggest(
            media: <PostMedia>[
              for (final item in _media) PostMedia(url: item.url, altText: ''),
            ],
            caption: _caption.text.trim(),
          ),
    );
  }

  /// Web `useComposer.addFiles` parity, over the picker seam: fill the
  /// remaining room, gate each candidate on type then size, and voice
  /// the FIRST violation — an overflowing selection overrides with the
  /// count copy (the web `dropError` ordering).
  Future<void> _addPhotos() async {
    final l10n = context.l10n;
    final room = ComposerScreen.maxPhotos - _media.length;
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: room);
    if (!mounted || picked.isEmpty) return;

    String? rejection;
    final accepted = <PickedMedia>[];
    for (final item in picked.take(room)) {
      if (!ComposerScreen.allowedTypes.contains(item.mimeType)) {
        rejection ??= l10n.composerRejectedType;
        continue;
      }
      if (item.sizeBytes > ComposerScreen.maxBytes) {
        rejection ??= l10n.composerRejectedSize;
        continue;
      }
      accepted.add(item);
    }
    if (picked.length > room) rejection = l10n.composerRejectedCount;

    setState(() => _media.addAll(accepted));
    if (accepted.isNotEmpty) _suggestTags();
    if (rejection != null) {
      showAppToast(context, rejection, kind: ToastKind.error);
    }
  }

  Future<void> _post() async {
    final l10n = context.l10n;
    // The toggle's value goes out only where the toggle was drawn.
    final snapshotOffered = ref.read(capabilitiesProvider).allowsPostsSnapshot;
    setState(() => _posting = true);
    // The gate's refusal is an answer, not a failure: it is kept out of
    // the toast and shown on the photo it names.
    MediaRefusedException? refused;
    // CLASS 4: a failed publish toasts and keeps the draft — the media
    // grid, caption and toggle stay exactly as the designer left them.
    final ok = await runAction(context, () async {
      final composerContext = await ref.read(composerContextProvider.future);
      // Without a name the alt text is left to the server, which writes
      // the same default from the designer's own profile.
      final name = composerContext.designerDisplayName.trim();
      final altText = name.isEmpty ? '' : l10n.composerAltTextDefault(name);
      try {
        final created = await ref
            .read(engagementActionsProvider.notifier)
            .createPost(
              caption: _caption.text.trim(),
              media: <PostMedia>[
                // Alt text is required (design.md §5) and mobile v1 has no
                // alt-text field — every item carries the default.
                for (final item in _media)
                  PostMedia(url: item.url, altText: altText),
              ],
              snapshotSessionId: snapshotOffered && _attachSnapshot
                  ? composerContext.latestSnapshotSessionId
                  : null,
              styleTags: ref.read(composerTagsProvider).styleTags,
            );
        await _tagModels(created.id);
      } on MediaRefusedException catch (error) {
        refused = error;
      }
    });
    if (!mounted) return;
    setState(() => _posting = false);
    final refusal = refused;
    if (refusal != null) {
      // A lone photo is the one refused; otherwise the answer must name it.
      final index = _media.length == 1 ? 0 : refusal.index;
      if (index != null && index >= 0 && index < _media.length) {
        setState(() => _refusals[_media[index]] = _Refused(refusal.refusal));
      } else {
        // Nothing to pin it on: the gateway's sentence still reaches the
        // designer, and the draft stays as it was.
        showAppToast(context, refusal.refusal.message, kind: ToastKind.error);
      }
      return;
    }
    if (ok) {
      // The post leads the feed (web B5: publish → the feed) — land the
      // author on the Following tab, where it leads.
      ref.read(feedLandingTabProvider.notifier).request(FeedTab.following);
      const HomeRoute().go(context);
    }
  }

  /// Saves the tagged models on the published look; a failed save leaves the
  /// post published and says so.
  Future<void> _tagModels(String postId) async {
    if (_taggedModels.isEmpty) return;
    final failed = context.l10n.modelTagsFailed;
    try {
      final saved = await ref.read(modelsRepositoryProvider).setPostModelTags(
        postId,
        <String>[for (final model in _taggedModels) model.username],
      );
      ref
          .read(modelTagOverridesProvider.notifier)
          .set(postId, saved.isEmpty ? _taggedModels : saved);
    } on Object {
      if (mounted) showAppToast(context, failed, kind: ToastKind.error);
    }
  }

  /// Send a refused, unsure photo to our team; the card tracks the
  /// request and never toasts (a failed ask reads "Try again" in place).
  Future<void> _askForReview(PickedMedia item) async {
    final refused = _refusals[item];
    final token = refused?.refusal.appealToken;
    if (refused == null || token == null) return;
    setState(() => refused.review = _Review.asking);
    try {
      await ref.read(engagementActionsProvider.notifier).askForReview(token);
      if (!mounted) return;
      setState(() => refused.review = _Review.sent);
    } on Object {
      if (!mounted) return;
      setState(() => refused.review = _Review.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    // The draft's tags live as long as the screen does: a suggestion that
    // lands before the Category and Tags step is drawn must not be dropped
    // with the provider.
    ref.watch(composerTagsProvider.select((_) => null));

    // The snapshot toggle waits on the server (docs/pages.md C15).
    final snapshotOffered = ref.watch(
      capabilitiesProvider.select((report) => report.allowsPostsSnapshot),
    );

    // A refused photo has to leave before the post can go out.
    final canPost =
        _media.isNotEmpty &&
        _caption.text.trim().isNotEmpty &&
        !_posting &&
        _refusals.isEmpty;

    OutlineInputBorder inputBorder(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(radii.md),
          borderSide: BorderSide(color: color, width: width),
        );

    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        // Deep-linked with an empty stack: back to the home feed.
        const HomeRoute().go(context);
      }
    }

    final photosLabel = Text(
      l10n.composerPhotosLabel(_media.length),
      style: typography.label.copyWith(color: colors.textSecondary),
    );
    // The picture grid: the tile shape and gap of every grid of pictures
    // (C86), three across, so on an iPad the tiles fill the photos pane.
    Widget grid() => GridView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: photoGridDelegate(columns: 3),
      children: <Widget>[
        for (final (index, item) in _media.indexed)
          _MediaTile(
            image: seedMediaImage(item.url),
            stripLabel: _posting
                ? l10n.composerUploading
                : (_refusals.containsKey(item)
                      ? l10n.composerNotAccepted
                      : null),
            removeLabel: l10n.composerRemovePhoto(index + 1),
            // Null handler while the publish is in flight: the dot stays
            // painted (frame parity), taps are ignored.
            onRemove: _posting
                ? null
                : () {
                    setState(() {
                      _refusals.remove(item);
                      _media.removeAt(index);
                    });
                    _suggestTags();
                  },
          ),
        if (_media.length < ComposerScreen.maxPhotos)
          _AddTile(
            label: l10n.composerAddPhotos,
            onTap: _posting ? null : _addPhotos,
          ),
      ],
    );
    final refusalCards = <Widget>[
      for (final (index, item) in _media.indexed)
        if (_refusals[item] case final refused?)
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
            child: _RefusalCard(
              position: index + 1,
              refused: refused,
              onAskForReview: () => unawaited(_askForReview(item)),
            ),
          ),
    ];
    final limits = Text(
      l10n.composerLimitsHelper,
      style: typography.caption.copyWith(color: colors.textSecondary),
    );
    final captionLabel = Text(
      l10n.composerCaptionLabel,
      style: typography.label.copyWith(color: colors.textPrimary),
    );
    Widget captionField({
      int? minLines = 2,
      int? maxLines = 5,
      bool expands = false,
    }) => Builder(
      builder: (context) => TextField(
        scrollPadding: FloatingBarClearance.scrollPaddingOf(context),
        controller: _caption,
        readOnly: _posting,
        minLines: expands ? null : minLines,
        maxLines: expands ? null : maxLines,
        expands: expands,
        textAlignVertical: TextAlignVertical.top,
        maxLength: 500,
        style: typography.body.copyWith(color: colors.textPrimary),
        cursorColor: colors.accentDefault,
        decoration: InputDecoration(
          hintText: l10n.composerCaptionHint,
          hintStyle: typography.body.copyWith(color: colors.textSecondary),
          isDense: true,
          filled: true,
          fillColor: colors.bgSurface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s12,
            vertical: AppSpaceTokens.s12,
          ),
          border: inputBorder(colors.lineStrong),
          enabledBorder: inputBorder(colors.lineStrong),
          focusedBorder: inputBorder(colors.accentDefault, width: 2),
          // The DS textarea's 0/500 counter is cropped out of the C15
          // frames — the limit holds, the counter stays hidden.
          counterText: '',
        ),
      ),
    );
    final tagsStep = _media.isEmpty
        ? null
        : ComposerTagsStep(enabled: !_posting);
    final modelTags = ModelTagStep(
      tagged: _taggedModels,
      enabled: !_posting,
      onChanged: (models) => setState(() => _taggedModels = models),
    );
    final snapshot = _SnapshotToggleCard(
      title: l10n.composerSnapshotTitle,
      helper: l10n.composerSnapshotHelper,
      value: _attachSnapshot,
      // Locked while in flight: the payload was read at submit — a
      // mid-upload flip would silently not apply.
      onChanged: _posting
          ? null
          : (value) => setState(() => _attachSnapshot = value),
    );
    final postButton = Button(
      label: l10n.composerPost,
      loading: _posting,
      expand: true,
      onPressed: canPost ? _post : null,
    );

    if (!context.windowClass.isCompact) {
      // C84: the photos fill the preview pane (a large add area, then a
      // wide grid), the caption and the snapshot beside or under them.
      final photos = LayoutBuilder(
        builder: (context, box) {
          final margin = AdaptiveMetrics.pageMargin(context.windowSize.width);
          return ListView(
            padding: EdgeInsets.fromLTRB(
              margin,
              AppSpaceTokens.s24,
              margin,
              AppSpaceTokens.s24,
            ),
            children: <Widget>[
              photosLabel,
              const SizedBox(height: AppSpaceTokens.s8),
              if (_media.isEmpty) ...<Widget>[
                _AddZone(
                  label: l10n.composerAddPhotos,
                  height: math.max(120, box.maxHeight - 140),
                  fill: colors.bgRaised,
                  onTap: _posting ? null : _addPhotos,
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                limits,
              ] else
                grid(),
              ...refusalCards,
            ],
          );
        },
      );
      return CreatorFormPage(
        header: AppHeader(
          title: l10n.composerTitle,
          backLabel: l10n.storyBackLabel,
          onBack: back,
        ),
        preview: photos,
        previewGround: colors.bgGround,
        // The photos are the post: they take most of a tall window.
        portraitPreviewShare: 0.58,
        primary: <Widget>[
          if (AdaptiveMetrics.isLandscape(context.windowSize))
            // Landscape: the caption takes the pane's rows above the
            // snapshot and Post.
            CreatorGrow(
              minHeight: 180,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  captionLabel,
                  Expanded(child: captionField(expands: true)),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                captionLabel,
                captionField(minLines: 6, maxLines: 10),
              ],
            ),
          ?tagsStep,
          modelTags,
        ],
        secondary: <Widget>[if (snapshotOffered) snapshot],
        actions: postButton,
      );
    }

    return Scaffold(
      backgroundColor: context.pageGround,
      appBar: AppTopBar(
        kind: AppTopBarKind.sub,
        title: l10n.composerTitle,
        onBack: back,
      ),
      resizeToAvoidBottomInset: false,
      body: FloatingBarHost(
        body: KeyboardFit(
          child: Builder(
            builder: (context) => ListView(
              padding: appScrollPadding(
                context,
                const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s24,
                ),
              ),
              children: <Widget>[
                photosLabel,
                const SizedBox(height: AppSpaceTokens.s8),
                if (_media.isEmpty) ...<Widget>[
                  _AddZone(
                    label: l10n.composerAddPhotos,
                    onTap: _posting ? null : _addPhotos,
                  ),
                  const SizedBox(height: AppSpaceTokens.s12),
                  limits,
                ] else
                  grid(),
                ...refusalCards,
                const SizedBox(height: AppSpaceTokens.s24),
                captionLabel,
                const SizedBox(height: AppSpaceTokens.s8),
                captionField(),
                if (snapshotOffered) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s24),
                  snapshot,
                ],
                if (tagsStep != null) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s24),
                  tagsStep,
                ],
                const SizedBox(height: AppSpaceTokens.s24),
                modelTags,
              ],
            ),
          ),
        ),
        bar: FloatingActionBar(actions: <Widget>[postButton]),
      ),
    );
  }
}

/// The remove dot / uploading strip scrim: an over-media surface, so it
/// stays dark ink in both themes (tokens would invert it off the photo).
const Color _onMediaScrim = AppFixedColors.onMediaScrim;

/// The empty-state dashed add-zone: full width, 120 tall, centred plus and
/// label, with the pressed, hover and focus states of every control.
class _AddZone extends StatelessWidget {
  const _AddZone({
    required this.label,
    required this.onTap,
    this.height = 120,
    this.fill,
  });

  final String label;

  /// 120 on a phone; the wide photos pane makes it the pane's drop area.
  final double height;

  /// The drop area's fill on the wide photos pane; none on a phone.
  final Color? fill;

  /// Null while the publish is in flight: painted the same, taps ignored.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return AppPressable(
      onPressed: onTap,
      semanticLabel: label,
      excludeSemantics: true,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          CustomPaint(
            painter: _DashedBorderPainter(
              color: colors.lineStrong,
              radius: radii.md,
            ),
            child: Container(
              height: height,
              width: double.infinity,
              decoration: fill == null
                  ? null
                  : BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(radii.md),
                    ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(AppIcons.plus, size: 24, color: colors.textPrimary),
                  const SizedBox(height: AppSpaceTokens.s14),
                  Text(
                    label,
                    style: typography.label.copyWith(color: colors.textPrimary),
                  ),
                ],
              ),
            ),
          ),
          ...appControlOverlays(
            context,
            state,
            radius: BorderRadius.circular(radii.md),
          ),
        ],
      ),
    );
  }
}

/// The grid's dashed add-tile: it fills its cell, centred plus.
class _AddTile extends StatelessWidget {
  const _AddTile({required this.label, required this.onTap});

  final String label;

  /// Null while the publish is in flight.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;

    return AppPressable(
      onPressed: onTap,
      semanticLabel: label,
      excludeSemantics: true,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          CustomPaint(
            painter: _DashedBorderPainter(color: colors.lineStrong, radius: 0),
            child: SizedBox.expand(
              child: Icon(AppIcons.plus, size: 24, color: colors.textPrimary),
            ),
          ),
          ...appControlOverlays(context, state, radius: BorderRadius.zero),
        ],
      ),
    );
  }
}

/// One picked-media tile: the preview under a top-right remove dot; the
/// uploading and refused states lay a strip across the tile's foot.
class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.image,
    required this.stripLabel,
    required this.removeLabel,
    required this.onRemove,
  });

  final ImageProvider<Object> image;

  /// "Uploading…" while the publish is in flight, "Not accepted" on a photo
  /// the gate refused; null shows none.
  final String? stripLabel;
  final String removeLabel;

  /// Null while the publish is in flight: the dot stays painted but ignores
  /// taps.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.bgRaised,
                    border: Border.all(color: colors.lineHairline),
                  ),
                  child: Image(image: image, fit: BoxFit.cover),
                ),
                if (stripLabel != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 18,
                      width: double.infinity,
                      color: _onMediaScrim,
                      alignment: Alignment.center,
                      child: Text(
                        stripLabel!,
                        style: typography.caption.copyWith(
                          color: colors.textOnMedia,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          PositionedDirectional(
            top: 0,
            end: 0,
            child: AppPressable(
              onPressed: onRemove,
              semanticLabel: removeLabel,
              excludeSemantics: true,
              builder: (context, state) => SizedBox.square(
                dimension: 44,
                child: Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpaceTokens.s4),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: state.pressed
                                  ? colors.textPrimary
                                  : _onMediaScrim,
                              shape: BoxShape.circle,
                            ),
                            child: SizedBox.expand(
                              child: Icon(
                                AppIcons.close,
                                size: 12,
                                color: colors.textOnMedia,
                              ),
                            ),
                          ),
                          ...appControlOverlays(
                            context,
                            state,
                            radius: BorderRadius.circular(radii.full),
                            ringInset: 2,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A photo the gate refused (docs/flows/upload-gate.md): the gateway's own
/// sentence and, for an unsure photo, Ask for Review. Once sent, the card
/// says so and the photo has to go before the post can.
class _RefusalCard extends StatelessWidget {
  const _RefusalCard({
    required this.position,
    required this.refused,
    required this.onAskForReview,
  });

  final int position;
  final _Refused refused;
  final VoidCallback onAskForReview;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.composerRefusedPhoto(position),
            style: typography.label.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s4),
          Text(
            refused.refusal.message,
            style: typography.caption.copyWith(color: colors.stateDanger),
          ),
          if (refused.refusal.canAskForReview &&
              refused.review != _Review.sent) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Button(
              label: l10n.composerAskForReview,
              kind: ButtonKind.ghost,
              size: ButtonSize.sm,
              loading: refused.review == _Review.asking,
              onPressed: refused.review == _Review.asking
                  ? null
                  : onAskForReview,
            ),
          ],
          if (refused.review == _Review.sent) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              l10n.composerReviewSent,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ],
          if (refused.review == _Review.failed) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              l10n.composerReviewFailed,
              style: typography.caption.copyWith(color: colors.stateDanger),
            ),
          ],
        ],
      ),
    );
  }
}

/// The snapshot-attach card: ruler glyph, title and helper, and the switch,
/// ON by default. The whole card is the tap target.
class _SnapshotToggleCard extends StatelessWidget {
  const _SnapshotToggleCard({
    required this.title,
    required this.helper,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String helper;
  final bool value;

  /// Null while the publish is in flight: the switch renders its disabled
  /// state and ignores taps.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.lg);

    return AppPressable(
      onPressed: onChanged == null ? null : () => onChanged!(!value),
      isButton: false,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            decoration: BoxDecoration(
              color: colors.bgSurface,
              border: Border.all(color: colors.lineHairline),
              borderRadius: radius,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: AppSpaceTokens.s2),
                  child: Icon(
                    AppIcons.ruler,
                    size: 24,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: typography.label.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpaceTokens.s4),
                      Text(
                        helper,
                        style: typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                Semantics(
                  label: title,
                  child: IgnorePointer(
                    child: AppSwitch(value: value, onChanged: onChanged),
                  ),
                ),
              ],
            ),
          ),
          ...appControlOverlays(context, state, radius: radius),
        ],
      ),
    );
  }
}

/// 1.5px dashed rounded-rect stroke (Flutter's `Border` cannot dash, so the
/// painter walks the rrect path).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    const dash = 6.0;
    const gap = 4.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          Radius.circular(radius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = distance + dash;
        canvas.drawPath(
          metric.extractPath(
            distance,
            next > metric.length ? metric.length : next,
          ),
          paint,
        );
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      color != oldDelegate.color || radius != oldDelegate.radius;
}
