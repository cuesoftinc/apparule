import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/reviews/data/review_repository.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:apparule/src/features/reviews/presentation/review_widgets.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The reviews of a designer or a look: the rating and each review with the
/// designer's reply, Report on the ones the viewer did not write and Reply
/// for the designer. The skeleton has the shape of the loaded list.
Future<void> showReviewsSheet(
  BuildContext context, {
  required ReviewScope scope,
  required String designerName,
}) => Sheet.show<void>(
  context,
  title: context.l10n.reviewsTitle,
  child: ReviewsList(scope: scope, designerName: designerName),
);

class ReviewsList extends ConsumerWidget {
  const ReviewsList({
    required this.scope,
    required this.designerName,
    super.key,
  });

  final ReviewScope scope;
  final String designerName;

  Future<void> _reply(
    BuildContext context,
    WidgetRef ref,
    Review review,
  ) async {
    final body = await showReplySheet(context);
    if (body == null) return;
    try {
      final answered = await ref
          .read(reviewRepositoryProvider)
          .reply(review.id, body);
      ref
          .read(reviewsProvider(scope).notifier)
          .mutate(
            (items) => <Review>[
              for (final r in items)
                if (r.id == review.id) answered else r,
            ],
          );
    } on Object {
      if (context.mounted) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger != null) {
          showAppToastOn(
            messenger,
            context.l10n.reviewReplyFailed,
            kind: ToastKind.error,
          );
        }
      }
    }
  }

  /// The most a long list takes of the sheet before it scrolls inside it.
  static const double _listShare = 0.6;

  /// Up to this many reviews with no page left show whole, with no scroll.
  static const int _whole = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(reviewsProvider(scope));
    final rating = ref.watch(reviewSummaryProvider(scope));
    return switch (state) {
      AsyncData(:final value) when value.items.isEmpty && !value.hasMore =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s24),
          child: Text(
            l10n.reviewsEmpty,
            textAlign: TextAlign.center,
            style: context.appType.body.copyWith(
              color: context.appColors.textSecondary,
            ),
          ),
        ),
      AsyncData(:final value) => _loaded(context, ref, value, rating),
      AsyncError() => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(l10n.reviewsLoadFailed, style: context.appType.body),
          const SizedBox(height: AppSpaceTokens.s12),
          Button(
            label: l10n.reviewsRetry,
            kind: ButtonKind.secondary,
            onPressed: () => ref
              ..invalidate(reviewsProvider(scope))
              ..invalidate(reviewSummaryProvider(scope)),
          ),
        ],
      ),
      _ => const Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RatingSummarySkeleton(),
          SizedBox(height: AppSpaceTokens.s12),
          ReviewCardSkeleton(),
          ReviewCardSkeleton(),
        ],
      ),
    };
  }

  Widget _loaded(
    BuildContext context,
    WidgetRef ref,
    PagedState<Review> page,
    AsyncValue<RatingSummary> rating,
  ) {
    final notifier = ref.read(reviewsProvider(scope).notifier);
    final children = <Widget>[
      switch (rating) {
        AsyncData(:final value) => RatingSummaryView(rating: value),
        _ => const RatingSummarySkeleton(),
      },
      const SizedBox(height: AppSpaceTokens.s12),
      for (final review in page.items)
        ReviewCard(
          key: ValueKey<String>(review.id),
          review: review,
          designerName: designerName,
          onReply: () => unawaited(_reply(context, ref, review)),
          onReport: () => unawaited(
            showReportSheet(
              context,
              ReportSubject(ReportSubjectKind.review, review.id),
            ),
          ),
        ),
    ];
    if (!page.hasMore && page.items.length <= _whole) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      );
    }
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * _listShare,
      child: PagedChildrenView<Review>(
        state: page,
        notifier: notifier,
        skeleton: const ReviewCardSkeleton(),
        padding: EdgeInsets.zero,
        screenInsets: false,
        onRefresh: () async {
          ref.invalidate(reviewSummaryProvider(scope));
          await notifier.refresh();
        },
        children: children,
      ),
    );
  }
}

/// The reviews row of a profile or a look: the average, the stars and the
/// count, or "No reviews yet"; it opens the reviews sheet.
class ReviewsEntry extends ConsumerWidget {
  const ReviewsEntry({
    required this.scope,
    required this.designerName,
    super.key,
  });

  final ReviewScope scope;
  final String designerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return switch (ref.watch(reviewSummaryProvider(scope))) {
      AsyncData(:final value) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: AppTapArea(
          onPressed: () => unawaited(
            showReviewsSheet(context, scope: scope, designerName: designerName),
          ),
          radius: BorderRadius.circular(AppRadiusTokens.full),
          semanticLabel: l10n.reviewsTitle,
          builder: (context, state) => Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s12,
              vertical: AppSpaceTokens.s12,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                if (value.count > 0) ...<Widget>[
                  Icon(
                    Icons.star_rounded,
                    size: AppIconTokens.compact,
                    color: colors.stateTight,
                  ),
                  Text(
                    value.average.toStringAsFixed(1),
                    key: const ValueKey<String>('reviews-average'),
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                ],
                Flexible(
                  child: Text(
                    value.count > 0
                        ? '· ${l10n.reviewsCount(value.count)}'
                        : l10n.reviewsCount(0),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.body.copyWith(color: colors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      AsyncError() => const SizedBox.shrink(),
      _ => Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s12),
        child: SkeletonText(style: type.body, width: 140),
      ),
    };
  }
}

/// The shopper's review form: stars, words and up to three photos. Resolves
/// with the review once it is sent, null when dismissed.
Future<Review?> showReviewFormSheet(
  BuildContext context, {
  required String orderId,
  required String designerName,
}) => Sheet.show<Review>(
  context,
  title: context.l10n.reviewRateOrder,
  child: _ReviewForm(orderId: orderId, designerName: designerName),
);

class _ReviewForm extends ConsumerStatefulWidget {
  const _ReviewForm({required this.orderId, required this.designerName});

  final String orderId;
  final String designerName;

  @override
  ConsumerState<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends ConsumerState<_ReviewForm> {
  final TextEditingController _text = TextEditingController();
  final List<String> _photos = <String>[];
  int _rating = 0;
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _valid => _rating > 0 && _text.text.trim().isNotEmpty;

  Future<void> _addPhotos() async {
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: reviewMaxPhotos - _photos.length);
    if (!mounted || picked.isEmpty) return;
    setState(() {
      _photos
        ..addAll(picked.map((p) => p.url))
        ..removeRange(
          _photos.length > reviewMaxPhotos ? reviewMaxPhotos : _photos.length,
          _photos.length,
        );
    });
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final review = await ref
          .read(reviewRepositoryProvider)
          .create(
            widget.orderId,
            rating: _rating,
            body: _text.text.trim(),
            photoPaths: List<String>.of(_photos),
          );
      if (mounted) Navigator.of(context).pop(review);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppLayoutTokens.blockGap,
      children: <Widget>[
        Text(
          l10n.reviewFormIntro(widget.designerName),
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        StarPicker(
          value: _rating,
          onChanged: (n) => setState(() => _rating = n),
        ),
        AppTextField(
          label: l10n.reviewTextLabel,
          controller: _text,
          maxLines: 5,
          maxLength: reviewMaxChars,
          hintText: l10n.reviewTextHint,
          onChanged: (_) => setState(() {}),
        ),
        Text(
          l10n.reviewPhotos(reviewMaxPhotos),
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        SizedBox(
          height: 80,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount:
                _photos.length + (_photos.length < reviewMaxPhotos ? 1 : 0),
            separatorBuilder: (context, index) =>
                const SizedBox(width: AppSpaceTokens.s8),
            itemBuilder: (context, i) {
              if (i >= _photos.length) {
                return AppTapArea(
                  onPressed: () => unawaited(_addPhotos()),
                  radius: BorderRadius.circular(context.appRadii.md),
                  semanticLabel: l10n.reviewAddPhoto,
                  builder: (context, state) => Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      border: Border.all(color: colors.lineStrong),
                      borderRadius: BorderRadius.circular(context.appRadii.md),
                    ),
                    child: Icon(AppIcons.imageAdd, color: colors.textSecondary),
                  ),
                );
              }
              return Stack(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(context.appRadii.md),
                    child: Image(
                      image: seedMediaImage(
                        _photos[i],
                        width: ImageWidth.thumb,
                      ),
                      width: 80,
                      height: 80,
                      fit: BoxFit.cover,
                    ),
                  ),
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: AppTapArea(
                      onPressed: () => setState(() => _photos.removeAt(i)),
                      radius: BorderRadius.circular(AppRadiusTokens.lg),
                      semanticLabel: l10n.reviewRemovePhoto,
                      builder: (context, state) => SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          AppIcons.close,
                          size: AppIconTokens.small,
                          color: colors.textOnMedia,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (_failed)
          Text(
            l10n.reviewSendFailed,
            style: type.caption.copyWith(color: colors.stateDanger),
          ),
        Button(
          label: l10n.reviewSend,
          expand: true,
          loading: _busy,
          onPressed: _valid && !_busy ? () => unawaited(_send()) : null,
        ),
      ],
    );
  }
}

/// The designer's one reply; resolves with the words, or null.
Future<String?> showReplySheet(BuildContext context) => Sheet.show<String>(
  context,
  title: context.l10n.reviewReplyTitle,
  child: const _ReplyForm(),
);

class _ReplyForm extends StatefulWidget {
  const _ReplyForm();

  @override
  State<_ReplyForm> createState() => _ReplyFormState();
}

class _ReplyFormState extends State<_ReplyForm> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Text(
          l10n.reviewReplyIntro,
          style: context.appType.body.copyWith(
            color: context.appColors.textSecondary,
          ),
        ),
        AppTextField(
          label: l10n.reviewReplyLabel,
          controller: _text,
          maxLines: 4,
          maxLength: reviewMaxChars,
          hintText: l10n.reviewReplyHint,
          onChanged: (_) => setState(() {}),
        ),
        Button(
          label: l10n.reviewReplySend,
          expand: true,
          onPressed: _text.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_text.text.trim()),
        ),
      ],
    );
  }
}
