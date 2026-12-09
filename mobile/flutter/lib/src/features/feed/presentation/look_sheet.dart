import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:apparule/src/features/measurements/presentation/measure_when_needed.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The look behind a post: its title where the caller has none, and whether
/// Try On has anything for it.
final FutureProviderFamily<TryOnLook, String> _lookProvider = FutureProvider
    .autoDispose
    .family<TryOnLook, String>(
      (ref, postId) => ref.watch(tryOnRepositoryProvider).look(postId),
    );

/// The Look Sheet card of medium and expanded windows (Figma Look Sheet, its
/// Try On, Loading and Error states): the look's picture, its designer with
/// Follow, the price, the fit read-out, the two ways on, Request This Look
/// and Try On, and Message Designer under them. [tryOn] makes Try On the
/// primary button. Try On shows once the look is known to offer something
/// to try (a render the server serves, a fit point or a fabric or colour);
/// otherwise Request This Look stands alone as the primary button.
class LookSheet extends ConsumerStatefulWidget {
  const LookSheet({
    required this.postId,
    required this.outer,
    this.title,
    this.tryOn = false,
    super.key,
  });

  final String postId;

  /// The context routes are pushed from once the card closes.
  final BuildContext outer;
  final String? title;
  final bool tryOn;

  @override
  ConsumerState<LookSheet> createState() => _LookSheetState();
}

class _LookSheetState extends ConsumerState<LookSheet> {
  bool _followed = false;

  void _go(VoidCallback open) {
    Navigator.of(context).pop();
    if (widget.outer.mounted) open();
  }

  /// Request This Look needs only the post's id, so it opens the request
  /// flow whether or not the post itself has loaded.
  void _request() => whenMeasured(
    widget.outer,
    ref,
    () => _go(
      () => unawaited(
        RequestRoute(postId: widget.postId).push<void>(widget.outer),
      ),
    ),
  );

  /// Message Designer (C80): the card closes and the chat with the look's
  /// designer opens with the look attached above the composer.
  void _message(String username) {
    final conversations = ref.read(conversationRepositoryProvider);
    final attach = ref.read(attachedLookProvider.notifier);
    final postId = widget.postId;
    _go(
      () => unawaited(
        runAction(widget.outer, () async {
          final summary = await conversations.create(<String>[username]);
          attach.attach(summary.id, postId);
          if (widget.outer.mounted) {
            await ChatRoute(id: summary.id).push<void>(widget.outer);
          }
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final post = ref.watch(postDetailViewModelProvider(widget.postId));
    final look = ref.watch(_lookProvider(widget.postId)).value;
    final title = widget.title ?? look?.title ?? '';
    return Sheet(
      title: title,
      compactHead: true,
      bodyPadding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
      child: switch (post) {
        AsyncValue(:final value?) => _body(
          context,
          value,
          tryable:
              look?.offersTryOn(
                rendersServed: ref.capabilityOn(Capability.tryOnRender),
              ) ??
              false,
        ),
        AsyncError() => StateMessage(
          kind: StateMessageKind.error,
          icon: LucideIcons.circleAlert,
          title: l10n.lookSheetErrorTitle,
          body: l10n.reelsErrorBody,
          actionLabel: l10n.homeTryAgain,
          onAction: () =>
              ref.invalidate(postDetailViewModelProvider(widget.postId)),
          secondaryLabel: l10n.lookSheetRequest,
          onSecondary: _request,
        ),
        _ => const _LookLoading(),
      },
    );
  }

  Widget _body(BuildContext context, Post post, {required bool tryable}) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final fits = ref.watch(feedFitDetailProvider).value;
    final converted = post.basePriceCents == null
        ? null
        : convertedCompact(
            post.basePriceCents!,
            from: post.currency,
            to: ref.watch(viewerCurrencyProvider),
            rates: ref.watch(fxRatesProvider).value,
          );
    final radius = BorderRadius.circular(context.appRadii.lg);
    Widget action(String label, VoidCallback onPressed, {required bool main}) =>
        Expanded(
          child: Button(
            label: label,
            onPressed: onPressed,
            kind: main ? ButtonKind.primary : ButtonKind.secondary,
            expand: true,
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (post.media.isNotEmpty)
          ClipRRect(
            borderRadius: radius,
            child: SizedBox(
              height: 220,
              width: double.infinity,
              child: Image(
                image: seedMediaImage(post.media.first.url),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                excludeFromSemantics: true,
              ),
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s12),
        Row(
          children: <Widget>[
            Avatar(
              name: post.designer.username,
              image: seedMediaImageOrNull(post.designer.avatarUrl),
              size: AvatarSize.s32,
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Text(
                post.designer.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            ),
            FollowChip(
              label: _followed ? l10n.reelsFollowing : l10n.reelsFollow,
              following: _followed,
              onPressed: () {
                setState(() => _followed = !_followed);
                unawaited(
                  ref
                      .read(postRepositoryProvider)
                      .setFollow(post.designer.username, follow: _followed),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s4,
          children: <Widget>[
            Text(
              postPriceLabel(l10n, post),
              style: type.heading.copyWith(color: colors.textPrimary),
            ),
            if (converted != null)
              Text(
                l10n.feedPriceAbout(converted),
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            AppBadge(label: l10n.feedMadeToMeasure),
          ],
        ),
        if (fits != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s12),
          Row(
            children: <Widget>[
              AppBadge(label: l10n.feedFitTitle, kind: AppBadgeKind.fitsYou),
              const SizedBox(width: AppSpaceTokens.s8),
              Flexible(
                child: Text(
                  fits,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ],
        if (post.turnaroundDays > 0) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s12),
          Text(
            l10n.lookSheetReady(post.turnaroundDays),
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpaceTokens.s16),
        Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            action(
              l10n.lookSheetRequest,
              _request,
              main: !(widget.tryOn && tryable),
            ),
            if (tryable)
              action(
                l10n.tryOnTitle,
                () => whenMeasured(
                  widget.outer,
                  ref,
                  () => _go(
                    () => unawaited(
                      Navigator.of(widget.outer).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => TryOnScreen(postId: post.id),
                        ),
                      ),
                    ),
                  ),
                ),
                main: widget.tryOn,
              ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        Button(
          label: l10n.lookSheetMessageDesigner,
          icon: LucideIcons.send,
          kind: ButtonKind.ghost,
          expand: true,
          onPressed: () => _message(post.designer.username),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
      ],
    );
  }
}

/// Loading: the picture, two lines and the two buttons as blocks.
class _LookLoading extends StatelessWidget {
  const _LookLoading();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Skeleton.block(width: double.infinity, height: 220, radius: 16),
        Skeleton.block(width: 160, height: 12),
        Skeleton.block(width: 100, height: 12),
        Skeleton.block(width: double.infinity, height: 44, radius: 12),
        Skeleton.block(width: double.infinity, height: 44, radius: 12),
      ],
    );
  }
}
