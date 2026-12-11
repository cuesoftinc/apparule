import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/reviews/data/review_repository.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:apparule/src/features/reviews/presentation/review_sheets.dart';
import 'package:apparule/src/features/reviews/presentation/review_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What a delivered order offers after delivery (R48): the shopper's Rate This
/// Order until they have reviewed, then the review with the designer's reply,
/// and Reply for the designer. Shared by the phone and the iPad order pages.
class OrderReviewSection extends ConsumerStatefulWidget {
  const OrderReviewSection({required this.order, super.key});

  final Order order;

  @override
  ConsumerState<OrderReviewSection> createState() => _OrderReviewSectionState();
}

class _OrderReviewSectionState extends ConsumerState<OrderReviewSection> {
  /// The review sent or answered from this screen, ahead of the next read.
  Review? _latest;

  Future<void> _rate() async {
    final review = await showReviewFormSheet(
      context,
      orderId: widget.order.id,
      designerName: widget.order.designer.username,
    );
    if (review != null && mounted) setState(() => _latest = review);
  }

  Future<void> _reply(Review review) async {
    final body = await showReplySheet(context);
    if (body == null || !mounted) return;
    try {
      final updated = await ref
          .read(reviewRepositoryProvider)
          .reply(review.id, body);
      if (mounted) setState(() => _latest = updated);
    } on Object {
      if (mounted) {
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

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    if (order.status != OrderStatus.delivered) return const SizedBox.shrink();
    final l10n = context.l10n;
    final customer = order.viewerRole == OrderRole.customer;
    final review = _latest ?? order.review;
    final canRate = customer && review == null && !order.reviewed;
    if (!canRate && review == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: AppLayoutTokens.sectionGap),
        if (canRate)
          ButtonTouchTarget(
            child: Button(
              label: l10n.reviewRateOrder,
              expand: true,
              onPressed: () => unawaited(_rate()),
            ),
          ),
        if (review != null) ...<Widget>[
          Text(l10n.reviewYourReview, style: context.appType.bodyStrong),
          ReviewCard(
            review: review,
            designerName: order.designer.username,
            onReply: !customer && review.canReply
                ? () => unawaited(_reply(review))
                : null,
          ),
        ],
      ],
    );
  }
}
