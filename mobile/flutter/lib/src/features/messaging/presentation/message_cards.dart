import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/shared_look_card.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart'
    show statusPillOf;
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show openPost;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A look shared in a chat. The post-block step re-reads it, so a blocked
/// designer's look turns unavailable at once.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final sharedPostProvider = FutureProvider.autoDispose.family<Post, String>(
  (ref, id) => ref.watch(postRepositoryProvider).post(id),
);

// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final _orderProvider = FutureProvider.autoDispose.family<Order, String>(
  (ref, id) => ref.watch(orderRepositoryProvider).order(id),
);

/// A Story Reply bubble's story: the item id and its author, or a null
/// author for the signed-in account's own story (a reply it received).
typedef StoryReplyRef = ({String itemId, String? author});

// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final _storyStillProvider = FutureProvider.autoDispose
    .family<String?, StoryReplyRef>((ref, key) async {
      final author =
          key.author ??
          (await ref.watch(signedInViewerProvider.future)).username;
      if (author.isEmpty) return null;
      final group = await ref.watch(storyRepositoryProvider).group(author);
      for (final item in group.items) {
        if (item.id == key.itemId) return item.mediaAsset;
      }
      return null;
    });

/// The look a Shared Look bubble points at.
class SharedLookMessageCard extends ConsumerWidget {
  const SharedLookMessageCard({required this.postId, super.key});

  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final loaded = ref.watch(sharedPostProvider(postId));
    if (loaded.hasError) {
      return _Unavailable(label: l10n.chatLookUnavailable);
    }
    final post = loaded.value;
    final fits = ref.watch(feedFitDetailProvider).value;
    return SharedLookCard(
      title: post?.caption ?? '',
      price: post == null ? '' : postPriceLabel(l10n, post),
      authorName: post?.designer.displayName ?? '',
      image: post == null || post.media.isEmpty
          ? null
          : seedMediaImageOrNull(
              post.media.first.url,
              width: ImageWidth.tile,
              rungs: post.media.first.rungs,
            ),
      authorImage: seedMediaImageOrNull(
        post?.designer.avatarUrl,
        width: ImageWidth.avatar,
      ),
      fitLabel: fits == null ? null : l10n.feedFitTitle,
      onOpen: post == null ? null : () => openPost(context, post),
    );
  }
}

/// The look Message Designer attached, above the composer (Figma `Chat ·
/// Message Designer`): the Shared Look card with a close button that removes
/// the attachment.
class AttachedLookCard extends ConsumerWidget {
  const AttachedLookCard({
    required this.postId,
    required this.removeLabel,
    required this.onRemove,
    super.key,
  });

  final String postId;
  final String removeLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final loaded = ref.watch(sharedPostProvider(postId));
    final post = loaded.value;
    return AppComposerStrip(
      padding: const EdgeInsetsDirectional.only(
        start: AppLayoutTokens.itemGap,
        top: AppSpaceTokens.s4,
        end: AppSpaceTokens.s4,
        bottom: AppSpaceTokens.s4,
      ),
      child: loaded.hasError
          ? _Unavailable(label: l10n.chatLookUnavailable)
          : Row(
              children: <Widget>[
                Expanded(
                  child: MessageCardBody(
                    title: post?.caption ?? '',
                    subtitle: post == null
                        ? ''
                        : '${postPriceLabel(l10n, post)} · '
                              '${post.designer.displayName}',
                    image: post == null || post.media.isEmpty
                        ? null
                        : seedMediaImageOrNull(
                            post.media.first.url,
                            width: ImageWidth.tile,
                            rungs: post.media.first.rungs,
                          ),
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.close,
                  plain: true,
                  size: AppIconButtonSize.s,
                  semanticLabel: removeLabel,
                  onPressed: onRemove,
                ),
              ],
            ),
    );
  }
}

/// The outlined line a Shared Look bubble shows when the look is gone.
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s14,
        vertical: AppSpaceTokens.s10,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(context.appRadii.full),
        border: Border.all(color: colors.lineHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Icon(
            AppIcons.block,
            size: AppIconTokens.small,
            color: colors.textSecondary,
          ),
          Flexible(
            child: Text(
              label,
              style: context.appType.body.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// The order an Order Card bubble points at.
class OrderMessageCard extends ConsumerWidget {
  const OrderMessageCard({required this.orderId, super.key});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final order = ref.watch(_orderProvider(orderId)).value;
    final amount = order?.displayAmountCents;
    return MessageCardBody(
      title: order?.post.caption ?? '',
      subtitle: order == null
          ? ''
          : amount == null
          ? order.orderNumber
          : '${order.orderNumber} · '
                '${formatMoney(amount, currency: order.currency)}',
      image: seedMediaImageOrNull(
        order?.post.thumbUrl,
        width: ImageWidth.thumb,
      ),
      badge: order == null
          ? null
          : statusPillOf(order.status).label(context.l10n),
      actionLabel: l10n.chatViewOrder,
      onAction: order == null
          ? null
          : () => OrderDetailRoute(id: order.id).push<void>(context),
    );
  }
}

/// The story a Story Reply bubble answers.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final storyReplyStillProvider = _storyStillProvider;
