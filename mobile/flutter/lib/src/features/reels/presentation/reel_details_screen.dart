import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/cover_picker.dart';
import 'package:apparule/src/core/ui/creator_layouts.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/trim_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/core/video/clip_preview.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The Reel details form (Figma `Reel Creator · Details`): the trim bar, the
/// cover, the caption, the tagged look with its price, and Post Reel.
/// Loading is the form's skeleton, Error the check that failed (the button
/// reads Try Again), No Access an account that is not a designer. The same
/// screen on every window.
class ReelDetailsScreen extends StatelessWidget {
  const ReelDetailsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _ReelDetails();
}

class _ReelDetails extends ConsumerStatefulWidget {
  const _ReelDetails();

  @override
  ConsumerState<_ReelDetails> createState() => _ReelDetailsState();
}

class _ReelDetailsState extends ConsumerState<_ReelDetails> {
  static const int _maxCaption = 300;

  final TextEditingController _caption = TextEditingController();
  final TextEditingController _price = TextEditingController();

  @override
  void initState() {
    super.initState();
    final notifier = ref.read(reelDraftProvider.notifier);
    _caption.text = notifier.draft.caption;
    _syncPrice(notifier.draft.look);
    // Opened without a recording: back to the camera to record or pick one.
    unawaited(
      Future<void>.microtask(() {
        if (mounted && !notifier.draft.hasMedia) {
          const ReelRecordRoute().go(context);
        }
      }),
    );
  }

  @override
  void dispose() {
    _caption.dispose();
    _price.dispose();
    super.dispose();
  }

  void _syncPrice(Post? look) {
    final cents = look?.basePriceCents;
    _price.text = cents == null
        ? ''
        : minorToInput(cents, currency: look!.currency);
  }

  void _edit(ReelDraft Function(ReelDraft draft) change) {
    final notifier = ref.read(reelDraftProvider.notifier);
    notifier.draft = change(notifier.draft);
  }

  static String _name(Post post) {
    final caption = post.caption.trim();
    return caption.length > 24
        ? '${caption.substring(0, 24).trim()}…'
        : caption;
  }

  Future<void> _pickLook(List<Post> options) async {
    final l10n = context.l10n;
    final chosen = await Sheet.show<Post>(
      context,
      title: l10n.storyLookTagLabel,
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final post in options)
              MenuItem(
                icon: AppIcons.shirt,
                label: _name(post),
                detail: formatMoney(
                  post.basePriceCents!,
                  currency: post.currency,
                ),
                onPressed: () => Navigator.of(context).pop(post),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    _edit((d) => d.copyWith(look: chosen));
    _syncPrice(chosen);
  }

  Future<void> _uploadCover() async {
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isNotEmpty && mounted) {
      _edit(
        (d) => d.copyWith(
          poster: picked.first.url,
          cover: 0,
          coverChosen: true,
          coverPicture: picked.first.url,
        ),
      );
    }
  }

  void _post() {
    _edit((d) => d.copyWith(checkFailed: false));
    unawaited(ref.read(reelPostProvider.notifier).start());
    unawaited(const ReelPostingRoute().push<void>(context));
  }

  void _back() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final status = ref.watch(designerStatusProvider);
    final draft = ref.watch(reelDraftProvider);
    final looks = ref.watch(reelLookOptionsProvider);

    // The phone ends the form with the note and Post Reel.
    final compact = context.windowClass.isCompact;
    Widget screen(Widget body, {List<Widget> actions = const <Widget>[]}) =>
        AppScreen(
          surface: true,
          title: l10n.reelCreatorTitle,
          backLabel: l10n.storyBackLabel,
          onBack: _back,
          actions: actions,
          actionPlacement: AppActionPlacement.endOfContent,
          body: body,
        );
    final note = Text(
      l10n.reelRulesNote,
      textAlign: TextAlign.center,
      style: type.caption.copyWith(color: colors.textSecondary),
    );
    final post = Button(
      label: draft.checkFailed ? l10n.homeTryAgain : l10n.reelPostLabel,
      expand: true,
      onPressed: draft.canPost ? _post : null,
    );

    if (status case AsyncError() when !status.hasValue) {
      return screen(
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 162),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
              title: l10n.deleteAccountLoadFailedTitle,
              body: l10n.homeErrorBody,
              actionLabel: l10n.homeTryAgain,
              onAction: () => ref.invalidate(designerStatusProvider),
            ),
          ),
        ),
      );
    }
    // `GET /me` says the account is not a designer.
    final notDesigner = status.value?.enabled == false;
    if (notDesigner && !compact) {
      return DesignerGatePage(
        title: l10n.reelDesignersOnlyTitle,
        body: l10n.reelDesignersOnlyDetails,
        actionLabel: l10n.settingsBecomeDesigner,
        onAction: () => const DesignerOnboardingRoute().push<void>(context),
        onClose: _back,
      );
    }
    final header = AppHeader(
      title: l10n.reelCreatorTitle,
      backLabel: l10n.storyBackLabel,
      onBack: _back,
    );
    if (notDesigner) {
      return screen(
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 162),
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: AppIcons.lock,
              title: l10n.reelDesignersOnlyTitle,
              body: l10n.reelDesignersOnlyDetails,
              actionLabel: l10n.settingsBecomeDesigner,
              onAction: () =>
                  const DesignerOnboardingRoute().push<void>(context),
            ),
          ),
        ),
      );
    }
    if (!status.hasValue ||
        !draft.hasMedia ||
        (looks.isLoading && !looks.hasValue)) {
      if (!compact) {
        return CreatorFormPage(
          header: header,
          preview: const Skeleton(kind: SkeletonKind.media),
          primary: _FormSkeleton.blocks(context, top: true),
          secondary: _FormSkeleton.blocks(context, top: false),
        );
      }
      return screen(const _FormSkeleton());
    }

    final options = looks.value ?? const <Post>[];
    final image = draft.poster == null
        ? null
        : seedMediaImage(draft.poster!, width: ImageWidth.card);
    final frames = <ImageProvider<Object>?>[for (var i = 0; i < 8; i++) image];
    final covers = <ImageProvider<Object>?>[
      for (var i = 0; i < ReelDraft.coverFrames; i++) image,
    ];
    final look = draft.look;
    final trim = TrimBar(
      start: draft.start,
      end: draft.end,
      clip: draft.clip,
      frames: frames,
      startText: l10n.reelTrimStart,
      endText: l10n.reelTrimEnd,
      keptText: l10n.reelTrimSelected,
      startHandleLabel: l10n.reelTrimStartLabel,
      endHandleLabel: l10n.reelTrimEndLabel,
      onChanged: (start, end) =>
          _edit((d) => d.copyWith(start: start, end: end)),
    );
    final cover = CoverPicker(
      frames: covers,
      selected: draft.cover,
      title: l10n.reelCoverLabel,
      hint: l10n.reelCoverHint,
      uploadLabel: l10n.reelCoverUpload,
      frameLabel: l10n.reelCoverFrame,
      onSelect: (i) => _edit(
        (d) => d.copyWith(cover: i, coverChosen: true, clearCoverPicture: true),
      ),
      onUpload: () => unawaited(_uploadCover()),
    );
    final caption = AppTextField(
      label: l10n.reelCaptionLabel,
      hintText: l10n.fieldHintReelCaption,
      controller: _caption,
      maxLength: _maxCaption,
      textCapitalization: TextCapitalization.sentences,
      helperText: l10n.reelCaptionCount(
        draft.caption.characters.length,
        _maxCaption,
      ),
      onChanged: (text) => _edit((d) => d.copyWith(caption: text)),
    );
    final lookSelect = AppSelectField(
      label: l10n.reelLookLabel,
      value: look == null ? null : _name(look),
      hintText: l10n.reelLookHint,
      onPressed: options.isEmpty ? null : () => unawaited(_pickLook(options)),
    );
    // The tagged look's own price in its currency; before a look is tagged,
    // or for one with no price (and so no currency), the empty field reads in
    // the designer's looks' currency, else the viewer's.
    final currency = switch (look?.currency) {
      final String code when code.isNotEmpty => code,
      _ => switch (options.firstOrNull?.currency) {
        final String code when code.isNotEmpty => code,
        _ => ref.watch(viewerCurrencyProvider) ?? '',
      },
    };
    final price = MoneyInput(
      controller: _price,
      currency: currency,
      label: l10n.reelPriceLabel,
      hintText: l10n.fieldHintAmount,
      helperText: l10n.reelPriceHelper,
      readOnly: true,
      leading: true,
    );
    if (!compact) {
      // C84: the Reel's poster whole beside or above the form, the trim and
      // cover beside the caption, the look and its price.
      return CreatorFormPage(
        header: header,
        preview: CreatorPreview(
          image: image,
          child: draft.poster == null && draft.video != null
              ? ClipPreview(path: draft.video!)
              : null,
        ),
        primary: <Widget>[
          if (draft.checkFailed) const _CheckFailed(),
          trim,
          cover,
        ],
        secondary: <Widget>[caption, lookSelect, price],
        footnote: Text(
          l10n.reelRulesNote,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        actions: post,
      );
    }
    return screen(
      actions: compact ? <Widget>[note, post] : const <Widget>[],
      SingleChildScrollView(
        padding: appScrollPadding(
          context,
          const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s24,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            if (draft.checkFailed) const _CheckFailed(),
            TrimBar(
              start: draft.start,
              end: draft.end,
              clip: draft.clip,
              frames: frames,
              startText: l10n.reelTrimStart,
              endText: l10n.reelTrimEnd,
              keptText: l10n.reelTrimSelected,
              startHandleLabel: l10n.reelTrimStartLabel,
              endHandleLabel: l10n.reelTrimEndLabel,
              onChanged: (start, end) =>
                  _edit((d) => d.copyWith(start: start, end: end)),
            ),
            CoverPicker(
              frames: covers,
              selected: draft.cover,
              title: l10n.reelCoverLabel,
              hint: l10n.reelCoverHint,
              uploadLabel: l10n.reelCoverUpload,
              frameLabel: l10n.reelCoverFrame,
              onSelect: (i) => _edit(
                (d) => d.copyWith(
                  cover: i,
                  coverChosen: true,
                  clearCoverPicture: true,
                ),
              ),
              onUpload: () => unawaited(_uploadCover()),
            ),
            AppTextField(
              label: l10n.reelCaptionLabel,
              hintText: l10n.fieldHintReelCaption,
              controller: _caption,
              maxLength: _maxCaption,
              textCapitalization: TextCapitalization.sentences,
              helperText: l10n.reelCaptionCount(
                draft.caption.characters.length,
                _maxCaption,
              ),
              onChanged: (text) => _edit((d) => d.copyWith(caption: text)),
            ),
            AppSelectField(
              label: l10n.reelLookLabel,
              value: look == null ? null : _name(look),
              hintText: l10n.reelLookHint,
              onPressed: options.isEmpty
                  ? null
                  : () => unawaited(_pickLook(options)),
            ),
            MoneyInput(
              controller: _price,
              currency: currency,
              label: l10n.reelPriceLabel,
              hintText: l10n.fieldHintAmount,
              helperText: l10n.reelPriceHelper,
              readOnly: true,
              leading: true,
            ),
            if (!compact)
              Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpaceTokens.s12,
                  children: <Widget>[note, post],
                ),
              ),
            if (compact) const AppScreenTail(),
          ],
        ),
      ),
    );
  }
}

/// The check that failed: a danger glyph, the title and the line under it.
class _CheckFailed extends StatelessWidget {
  const _CheckFailed();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Icon(
            AppIcons.alertCircle,
            size: AppIconTokens.sm,
            color: colors.stateDanger,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.reelCheckFailedTitle,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                Text(
                  l10n.reelCheckFailedBody,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Reel Creator · Details · Loading: the trim bar and cover blocks, then
/// three labelled fields.
class _FormSkeleton extends StatelessWidget {
  const _FormSkeleton();

  /// The wide form's placeholders: the trim and cover blocks ([top]), or the
  /// three labelled fields.
  static List<Widget> blocks(BuildContext context, {required bool top}) {
    final md = context.appRadii.md;
    Widget field() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Skeleton.block(width: 80, height: 12),
        const SizedBox(height: AppSpaceTokens.s8),
        Skeleton.block(width: double.infinity, height: 52, radius: md),
      ],
    );
    return top
        ? <Widget>[
            Skeleton.block(width: double.infinity, height: 56, radius: md),
            Skeleton.block(width: double.infinity, height: 88, radius: md),
          ]
        : <Widget>[field(), field(), field()];
  }

  @override
  Widget build(BuildContext context) {
    final md = context.appRadii.md;
    Widget field() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Skeleton.block(width: 80, height: 12),
        const SizedBox(height: AppSpaceTokens.s8),
        Skeleton.block(width: double.infinity, height: 52, radius: md),
      ],
    );
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s8,
        AppSpaceTokens.s16,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          Skeleton.block(width: double.infinity, height: 56, radius: md),
          Skeleton.block(width: double.infinity, height: 88, radius: md),
          field(),
          field(),
          field(),
        ],
      ),
    );
  }
}
