import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The designers matching a query a host can invite: people search, designers
/// only; nothing until a name is typed.
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final designerSearchProvider = FutureProvider.autoDispose
    .family<List<MessagePerson>, String>((ref, query) async {
      if (query.trim().isEmpty) return const <MessagePerson>[];
      final people = await ref
          .watch(conversationRepositoryProvider)
          .people(query);
      return <MessagePerson>[
        for (final p in people)
          if (p.isDesigner) p,
      ].take(5).toList();
    });

/// A host invites designers to an event: search by username, add a message,
/// send; below, the invites sent with their answer, a pending one withdrawn.
class EventInvitesScreen extends ConsumerStatefulWidget {
  const EventInvitesScreen({required this.eventId, super.key});

  final String eventId;

  @override
  ConsumerState<EventInvitesScreen> createState() => _EventInvitesScreenState();
}

class _EventInvitesScreenState extends ConsumerState<EventInvitesScreen> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _message = TextEditingController();
  String _query = '';
  MessagePerson? _picked;
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _search.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final invites = ref.watch(eventInvitesProvider(widget.eventId));
    return LivePage(
      title: l10n.inviteTitle,
      body: switch (invites) {
        AsyncValue(:final value?) => _body(context, value),
        AsyncError() => LiveLoadFailed(
          title: l10n.eventsErrorTitle,
          onRetry: () => ref.invalidate(eventInvitesProvider(widget.eventId)),
        ),
        _ => const _InvitesSkeleton(),
      },
    );
  }

  Widget _body(BuildContext context, PagedState<EventInvite> page) {
    final invites = page.items;
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final results = ref.watch(designerSearchProvider(_query));
    final picked = _picked;
    return PagedChildrenView<EventInvite>(
      state: page,
      notifier: ref.read(eventInvitesProvider(widget.eventId).notifier),
      skeleton: const _InviteRowSkeleton(),
      children: <Widget>[
        SearchField(
          controller: _search,
          hint: l10n.inviteSearchHint,
          onChanged: (q) => setState(() {
            _query = q.trim().replaceFirst('@', '');
            _picked = null;
            _problem = null;
          }),
        ),
        if (picked == null && _query.isNotEmpty)
          switch (results) {
            AsyncValue(:final value?) when value.isEmpty => Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s16),
              child: Text(
                l10n.inviteNoResults,
                style: type.body.copyWith(color: colors.textSecondary),
              ),
            ),
            AsyncValue(:final value?) => Column(
              children: <Widget>[
                for (final p in value)
                  PersonRow(
                    name: p.displayName,
                    meta: '@${p.username}',
                    image: livePicture(p.avatarAsset),
                    followLabel: l10n.inviteSend,
                    followingLabel: l10n.inviteSend,
                    onPressed: () => setState(() => _picked = p),
                  ),
              ],
            ),
            _ => const SizedBox.shrink(),
          },
        if (picked != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s12,
              AppSpaceTokens.s16,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                PersonRow(
                  name: picked.displayName,
                  meta: '@${picked.username}',
                  image: livePicture(picked.avatarAsset),
                  followLabel: l10n.inviteSend,
                  followingLabel: l10n.inviteSend,
                ),
                if (_problem != null)
                  AppBannerRow(
                    tone: BannerTone.error,
                    icon: AppIcons.alertCircle,
                    message: _problem!,
                  ),
                AppTextField(
                  label: l10n.inviteMessage,
                  controller: _message,
                  hintText: l10n.inviteMessageHint,
                  maxLength: 280,
                ),
                Button(
                  label: l10n.inviteSend,
                  expand: true,
                  loading: _sending,
                  onPressed: _sending ? null : () => unawaited(_send(picked)),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Text(
            l10n.inviteListTitle,
            style: type.bodyStrong.copyWith(color: colors.textPrimary),
          ),
        ),
        if (invites.isEmpty && !page.hasMore)
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Text(
              '${l10n.inviteEmptyTitle}. ${l10n.inviteEmptyBody}',
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ),
        for (final invite in invites)
          _InviteRow(
            invite: invite,
            onWithdraw: invite.state == InviteState.pending
                ? () => unawaited(_withdraw(invite))
                : null,
          ),
      ],
    );
  }

  Future<void> _send(MessagePerson person) async {
    final l10n = context.l10n;
    setState(() {
      _sending = true;
      _problem = null;
    });
    try {
      await ref
          .read(eventRepositoryProvider)
          .inviteDesigner(
            widget.eventId,
            username: person.username,
            message: _message.text.trim(),
          );
      ref.invalidate(eventInvitesProvider(widget.eventId));
      if (!mounted) return;
      _search.clear();
      _message.clear();
      setState(() {
        _picked = null;
        _query = '';
        _sending = false;
      });
      showAppToast(context, l10n.inviteSent);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _problem = apiErrorCode(error) == 'duplicate'
            ? l10n.inviteDuplicate
            : l10n.actionFailedToast;
      });
    }
  }

  Future<void> _withdraw(EventInvite invite) async {
    await runAction(context, () async {
      await ref.read(eventRepositoryProvider).withdrawInvite(invite.id);
      ref.invalidate(eventInvitesProvider(widget.eventId));
    });
  }
}

/// One invite a host sent: the designer, the answer and Withdraw while
/// pending.
class _InviteRow extends StatelessWidget {
  const _InviteRow({required this.invite, required this.onWithdraw});

  final EventInvite invite;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final person = invite.invitee;
    final state = inviteStateLabel(l10n, invite.state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PersonRow(
          name: person?.displayName ?? '',
          meta: state,
          image: livePicture(person?.avatarAsset ?? ''),
          followLabel: l10n.inviteSend,
          followingLabel: l10n.inviteSend,
          onPressed: person == null
              ? null
              : () => unawaited(
                  PublicProfileRoute(
                    username: person.username,
                  ).push<void>(context),
                ),
        ),
        if (onWithdraw != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppSpaceTokens.s16,
              bottom: AppSpaceTokens.s8,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Button(
                label: l10n.inviteWithdraw,
                kind: ButtonKind.quietDanger,
                size: ButtonSize.sm,
                onPressed: onWithdraw,
              ),
            ),
          ),
      ],
    );
  }
}

/// The word for where an invite stands.
String inviteStateLabel(AppLocalizations l10n, InviteState state) =>
    switch (state) {
      InviteState.pending => l10n.invitePending,
      InviteState.accepted => l10n.inviteAccepted,
      InviteState.declined => l10n.inviteDeclined,
      InviteState.withdrawn => l10n.inviteWithdrawn,
    };

/// The invites page while it loads: the search field and three people rows.
class _InvitesSkeleton extends StatelessWidget {
  const _InvitesSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    children: <Widget>[
      const SizedBox(height: AppSpaceTokens.s8),
      LayoutBuilder(
        builder: (context, box) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Skeleton.block(
            width: box.maxWidth - 2 * AppSpaceTokens.s16,
            height: 44,
            radius: 12,
          ),
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      for (var i = 0; i < 3; i++) const _InviteRowSkeleton(),
    ],
  );
}

/// One invite row while it loads: the designer's picture and two lines.
class _InviteRowSkeleton extends StatelessWidget {
  const _InviteRowSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(
      horizontal: AppSpaceTokens.s16,
      vertical: AppSpaceTokens.s8,
    ),
    child: Row(
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Skeleton.block(width: 44, height: 44, round: true),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Skeleton.block(width: 120, height: 14, radius: 8),
            Skeleton.block(width: 80, height: 12, radius: 8),
          ],
        ),
      ],
    ),
  );
}
