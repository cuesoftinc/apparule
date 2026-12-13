import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Bookings: the requests sent to the signed-in model (accept or decline)
/// and the requests the account sent (cancel), as two sides of one list.
class BookingsScreen extends ConsumerStatefulWidget {
  const BookingsScreen({super.key});

  @override
  ConsumerState<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends ConsumerState<BookingsScreen> {
  BookingSide? _side;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isModel =
        ref.watch(myRolesProvider).value?.contains(modelRole) ?? false;
    final side = _side ?? (isModel ? BookingSide.model : BookingSide.requester);
    final bookings = ref.watch(bookingsProvider(side));
    return LivePage(
      title: l10n.bookingInboxTitle,
      body: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (isModel)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s8,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s12,
                ),
                child: AppSegmentedControl<BookingSide>(
                  segments: <(BookingSide, String)>[
                    (BookingSide.model, l10n.bookingTabModel),
                    (BookingSide.requester, l10n.bookingTabRequester),
                  ],
                  selected: side,
                  onChanged: (next) => setState(() => _side = next),
                ),
              ),
            Expanded(
              child: switch (bookings) {
                AsyncValue(:final value?)
                    when value.items.isEmpty && !value.hasMore =>
                  LiveStateView.empty(
                    icon: AppIcons.calendar,
                    title: l10n.bookingEmptyTitle,
                    body: side == BookingSide.model
                        ? l10n.bookingEmptyModel
                        : l10n.bookingEmptyRequester,
                  ),
                AsyncValue(:final value?) => PagedChildrenView<ModelBooking>(
                  state: value,
                  notifier: ref.read(bookingsProvider(side).notifier),
                  skeleton: const _BookingCardSkeleton(),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    0,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s24,
                  ),
                  children: <Widget>[
                    for (final booking in value.items)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppSpaceTokens.s12,
                        ),
                        child: BookingCard(booking: booking, side: side),
                      ),
                  ],
                ),
                AsyncError() => LiveLoadFailed(
                  title: l10n.bookingErrorTitle,
                  onRetry: () => ref.invalidate(bookingsProvider(side)),
                ),
                _ => const BookingsSkeleton(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The loading layout of the list: the same cards, with their avatar, name,
/// dates and the action row in place.
class BookingsSkeleton extends StatelessWidget {
  const BookingsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
    children: <Widget>[
      for (var i = 0; i < 3; i++)
        const Padding(
          padding: EdgeInsets.only(bottom: AppSpaceTokens.s12),
          child: _BookingCardSkeleton(),
        ),
    ],
  );
}

class _BookingCardSkeleton extends StatelessWidget {
  const _BookingCardSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return _BookingFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              const Skeleton.block(width: 44, height: 44, round: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SkeletonText(style: type.name, width: 140),
                    SkeletonText(style: type.caption, width: 100),
                  ],
                ),
              ),
              const Skeleton.block(width: 72, height: 28, round: true),
            ],
          ),
          const Skeleton.block(
            width: double.infinity,
            height: AppLayoutTokens.controlHeight,
            round: true,
          ),
        ],
      ),
    );
  }
}

class _BookingFrame extends StatelessWidget {
  const _BookingFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    decoration: BoxDecoration(
      color: context.appColors.bgSurface,
      borderRadius: BorderRadius.circular(context.appRadii.lg),
      border: Border.all(color: context.appColors.lineHairline),
    ),
    child: child,
  );
}

/// One booking: who, the days, the note and offer, its state, and the actions
/// the viewer's side may take.
class BookingCard extends ConsumerWidget {
  const BookingCard({required this.booking, required this.side, super.key});

  final ModelBooking booking;
  final BookingSide side;

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    Future<ModelBooking> Function(ModelsRepository repository) call,
  ) async {
    final failed = context.l10n.bookingActionFailed;
    final done = await runAction(
      context,
      () => call(ref.read(modelsRepositoryProvider)),
      failureText: failed,
    );
    if (done) {
      ref
        ..invalidate(bookingsProvider(BookingSide.model))
        ..invalidate(bookingsProvider(BookingSide.requester));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final other = side == BookingSide.model ? booking.requester : booking.model;
    final sameDay = booking.startsOn == booking.endsOn;
    final dates = sameDay
        ? l10n.bookingOneDay(formatMonthDayYear(booking.startsOn))
        : l10n.bookingDays(
            formatMonthDay(booking.startsOn),
            formatMonthDayYear(booking.endsOn),
          );
    final offer = booking.rateOfferMinor;
    final currency = booking.currency;
    final (label, kind) = switch (booking.state) {
      BookingState.pending => (l10n.bookingStatePending, AppBadgeKind.neutral),
      BookingState.accepted => (
        l10n.bookingStateAccepted,
        AppBadgeKind.fitsYou,
      ),
      BookingState.declined => (l10n.bookingStateDeclined, AppBadgeKind.ended),
      BookingState.cancelled => (
        l10n.bookingStateCancelled,
        AppBadgeKind.ended,
      ),
    };
    final pending = booking.state == BookingState.pending;
    final accepted = booking.state == BookingState.accepted;
    return _BookingFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          AppTapArea(
            onPressed: () => unawaited(
              ModelRoute(username: booking.model.username).push<void>(context),
            ),
            radius: BorderRadius.circular(context.appRadii.md),
            semanticLabel: '${other.displayName}, $dates',
            excludeSemantics: false,
            builder: (context, state) => Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Avatar(
                  name: other.displayName,
                  image: seedMediaImageOrNull(other.avatarUrl),
                  hairline: true,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        other.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.name.copyWith(color: colors.textPrimary),
                      ),
                      Text(
                        dates,
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                AppBadge(label: label, kind: kind),
              ],
            ),
          ),
          if (booking.eventTitle case final title?)
            Text(title, style: type.label.copyWith(color: colors.textPrimary)),
          if (booking.note.isNotEmpty)
            Text(
              booking.note,
              style: type.body.copyWith(color: colors.textPrimary),
            ),
          if (offer != null && currency != null)
            Text(
              l10n.bookingOffer(formatMoney(offer, currency: currency)),
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          if (side == BookingSide.model && pending)
            Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Expanded(
                  child: Button(
                    label: l10n.bookingDecline,
                    kind: ButtonKind.secondary,
                    onPressed: () => unawaited(
                      _act(context, ref, (r) => r.decline(booking.id)),
                    ),
                  ),
                ),
                Expanded(
                  child: Button(
                    label: l10n.bookingAccept,
                    onPressed: () => unawaited(_accept(context, ref)),
                  ),
                ),
              ],
            )
          else if (pending || accepted)
            Button(
              label: l10n.bookingCancel,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () =>
                  unawaited(_act(context, ref, (r) => r.cancel(booking.id))),
            ),
        ],
      ),
    );
  }

  Future<void> _accept(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    try {
      await ref.read(modelsRepositoryProvider).accept(booking.id);
      ref
        ..invalidate(bookingsProvider(BookingSide.model))
        ..invalidate(bookingsProvider(BookingSide.requester));
    } on DateTakenError {
      if (context.mounted) {
        showAppToast(context, l10n.bookingDateTaken, kind: ToastKind.error);
      }
    } on Object {
      if (context.mounted) {
        showAppToast(context, l10n.bookingActionFailed, kind: ToastKind.error);
      }
    }
  }
}
