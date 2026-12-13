import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/grounded_stream.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/conversation_row.dart' as ui;
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_split.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_card.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:apparule/src/features/messaging/presentation/messaging_providers.dart'
    show MessagesFolder;

/// Messages: the Figma `Inbox` and `Message Requests` frames. The header
/// with the compose button, the search field with its unread filter, the
/// Primary and Requests switch and the conversation rows, in Default,
/// Loading, Empty and Error.
class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({this.inPanes = false, super.key});

  /// The list pane of the iPad panes: rows select the open thread instead of
  /// pushing it, and the open row is marked.
  final bool inPanes;

  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen> {
  final TextEditingController _search = TextEditingController();
  bool _unreadOnly = false;
  RealtimeLink? _link;

  /// How often the folders are read while the socket is down.
  static const Duration inboxPollEvery = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    _link = RealtimeLink(
      client: ref.read(realtimeClientProvider),
      onFrame: (frame) {
        if (frame.type == 'inbox.updated') _catchUp();
      },
      onPoll: _catchUp,
      pollEvery: inboxPollEvery,
    )..start();
  }

  @override
  void dispose() {
    _link?.dispose();
    _search.dispose();
    super.dispose();
  }

  /// A ping or a poll: the loaded pages stay, the first page is read again.
  void _catchUp() {
    ref.invalidate(messagesUnreadCountProvider);
    catchUpInbox(ref);
  }

  void _retry() {
    ref
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider)
      ..invalidate(messagesUnreadCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.inPanes && hasPanes(context)) {
      return const MessagesSplit();
    }
    // A thread chosen in the panes stays open when the window narrows.
    final chosen = widget.inPanes
        ? null
        : ref.watch(selectedConversationProvider);
    if (chosen != null) {
      return GroundedStream(
        ground: context.appColors.bgSurface,
        child: ChatScreen(
          key: ValueKey<String>(chosen),
          id: chosen,
          onBack: () =>
              ref.read(selectedConversationProvider.notifier).select(null),
        ),
      );
    }
    final l10n = context.l10n;
    final folder = ref.watch(messagesFolderProvider);
    final requests = folder == MessagesFolder.requests;
    final list = ref.watch(requests ? requestsProvider : inboxProvider);
    final controls = _controls(context, folder);
    final body = switch (list) {
      AsyncValue(:final value?) => _Rows(
        key: const ValueKey<String>('rows'),
        inPanes: widget.inPanes,
        controls: controls,
        paged: value,
        rows: _filtered(value.items),
        filtering: _unreadOnly || _search.text.trim().isNotEmpty,
        requests: requests,
        nothingYet: value.items.isEmpty,
      ),
      AsyncError() => KeyedSubtree(
        key: const ValueKey<String>('error'),
        child: Column(
          children: <Widget>[
            controls,
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: tabBarClearance(context)),
                  child: StateMessage(
                    kind: StateMessageKind.error,
                    icon: AppIcons.alertCircle,
                    title: requests && !context.windowClass.isCompact
                        ? l10n.messagesRequestsErrorTitle
                        : l10n.messagesErrorTitle,
                    body: l10n.messagesErrorBody,
                    actionLabel: l10n.messagesErrorAction,
                    onAction: _retry,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      _ => KeyedSubtree(
        key: const ValueKey<String>('loading'),
        child: Column(
          children: <Widget>[
            controls,
            Expanded(
              child: ListView(
                physics: const NeverScrollableScrollPhysics(),
                children: <Widget>[
                  for (var i = 0; i < 8; i++)
                    const SkeletonRow(kind: SkeletonRowKind.conversation),
                ],
              ),
            ),
          ],
        ),
      ),
    };
    final page = ColoredBox(
      color: context.appColors.bgSurface,
      child: AppScreen(
        surface: true,
        title: l10n.messagesTitle,
        // On a phone Messages opens from Home's header: Back returns
        // there. The iPad rail holds it as an item.
        onBack: widget.inPanes || !context.windowClass.isCompact
            ? null
            : () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  const HomeRoute().go(context);
                }
              },
        backLabel: l10n.settingsBack,
        headerAction: AppIconButton(
          icon: AppIcons.edit,
          size: AppIconButtonSize.l,
          style: AppIconButtonStyle.bare,
          semanticLabel: l10n.messagesNewLabel,
          onPressed: () => unawaited(openNewMessage(context)),
        ),
        body: body,
      ),
    );
    if (widget.inPanes) return page;
    return GroundedStream(ground: context.appColors.bgSurface, child: page);
  }

  /// The search field with its unread filter and the Primary and Requests
  /// switch: the first rows of the list, and the top of every state.
  Widget _controls(BuildContext context, MessagesFolder folder) {
    final l10n = context.l10n;
    // The list pane keeps the 16 its pane edge was drawn with.
    final side = widget.inPanes
        ? AppSpaceTokens.s16
        : AppLayoutTokens.pageMargin;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        side,
        AppLayoutTokens.itemGap,
        side,
        AppLayoutTokens.itemGap,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppLayoutTokens.itemGap,
        children: <Widget>[
          SearchField(
            controller: _search,
            hint: _unreadOnly
                ? l10n.messagesSearchUnreadHint
                : l10n.messagesSearchHint,
            filterLabel: l10n.messagesFilterLabel,
            onChanged: (_) => setState(() {}),
            onFilter: () => setState(() => _unreadOnly = !_unreadOnly),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AppSegmentedControl<MessagesFolder>(
              segments: <(MessagesFolder, String)>[
                (MessagesFolder.primary, l10n.messagesTabPrimary),
                (MessagesFolder.requests, l10n.messagesTabRequests),
              ],
              selected: folder,
              onChanged: (next) {
                ref.read(selectedConversationProvider.notifier).select(null);
                ref.read(messagesFolderProvider.notifier).select(next);
              },
            ),
          ),
        ],
      ),
    );
  }

  List<ConversationSummary> _filtered(List<ConversationSummary> all) {
    final needle = _search.text.trim().toLowerCase();
    return <ConversationSummary>[
      for (final c in all)
        if ((!_unreadOnly || c.unread) &&
            (needle.isEmpty ||
                c.title.toLowerCase().contains(needle) ||
                c.lastLine.toLowerCase().contains(needle)))
          c,
    ];
  }
}

class _Rows extends ConsumerWidget {
  const _Rows({
    required this.inPanes,
    required this.controls,
    required this.paged,
    required this.rows,
    required this.filtering,
    required this.requests,
    required this.nothingYet,
    super.key,
  });

  final bool inPanes;

  /// The search field and folder switch, the first rows of the list.
  final Widget controls;

  /// The folder as loaded, and [rows] the part of it the search and the
  /// unread filter keep.
  final PagedState<ConversationSummary> paged;
  final List<ConversationSummary> rows;

  /// A search or the unread filter is on: the pages not yet loaded are read
  /// on, so what it finds is not limited to the first ones.
  final bool filtering;
  final bool requests;
  final bool nothingYet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final model = ref.read(
      requests ? requestsProvider.notifier : inboxProvider.notifier,
    );
    if (filtering &&
        paged.hasMore &&
        !paged.loadingMore &&
        paged.loadMoreError == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(model.loadMore()),
      );
    }
    if (rows.isEmpty) {
      final empty = nothingYet;
      return Column(
        children: <Widget>[
          controls,
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: tabBarClearance(context)),
                child: StateMessage(
                  kind: StateMessageKind.empty,
                  icon: empty ? AppIcons.messages : AppIcons.searchOff,
                  title: !empty
                      ? l10n.messagesNoMatchTitle
                      : requests
                      ? l10n.messagesRequestsEmptyTitle
                      : l10n.messagesEmptyTitle,
                  body: !empty
                      ? l10n.messagesNoMatchBody
                      : requests
                      ? l10n.messagesRequestsEmptyBody
                      : l10n.messagesEmptyBody,
                  actionLabel: empty && !requests
                      ? l10n.messagesEmptyAction
                      : null,
                  onAction: () => unawaited(openNewMessage(context)),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final now = ref.watch(clockProvider)();
    final open = inPanes ? ref.watch(selectedConversationProvider) : null;
    final more =
        paged.hasMore && !paged.loadingMore && paged.loadMoreError == null;
    return AppRefreshScrollView(
      onRefresh: () => runAction(context, model.refresh),
      onNearEnd: more ? () => unawaited(model.loadMore()) : null,
      slivers: <Widget>[
        SliverToBoxAdapter(child: controls),
        if (requests) SliverToBoxAdapter(child: _RequestsBanner()),
        SliverList(
          delegate: SliverChildListDelegate(<Widget>[
            for (final c in rows) _row(context, ref, c, now, open),
          ]),
        ),
        PagedFooter<ConversationSummary>(skeleton: const SizedBox(),
          state: paged,
          onRetry: () => unawaited(model.retry()),
          skeleton: const SkeletonRow(kind: SkeletonRowKind.conversation),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    ConversationSummary c,
    DateTime now,
    String? open,
  ) {
    final l10n = context.l10n;
    final kind = switch (c.kind) {
      ConversationKind.direct => ui.ConversationKind.direct,
      ConversationKind.group => ui.ConversationKind.group,
      ConversationKind.order => ui.ConversationKind.order,
      ConversationKind.request => ui.ConversationKind.request,
    };
    final preview = switch (c.kind) {
      ConversationKind.order => c.orderLine ?? c.lastLine,
      ConversationKind.group when c.lastAuthor != null => l10n.chatGroupFirst(
        c.lastAuthor!,
        c.lastLine,
      ),
      _ => c.lastLine,
    };
    return ui.ConversationRow(
      key: ValueKey<String>(c.id),
      kind: kind,
      name: c.title,
      preview: preview,
      time: formatAgo(c.lastAt, now: now),
      unread: c.unread,
      orderTag: l10n.messagesOrderTag,
      requestTag: l10n.messagesRequestTag,
      image: seedMediaImageOrNull(c.avatarAssets.firstOrNull),
      secondImage: seedMediaImageOrNull(
        c.avatarAssets.length > 1 ? c.avatarAssets[1] : null,
      ),
      selected: inPanes && open == c.id,
      onPressed: () {
        if (inPanes) {
          ref.read(openGroupInfoProvider.notifier).open(null);
          ref.read(selectedConversationProvider.notifier).select(c.id);
          return;
        }
        final orderId = c.orderId;
        unawaited(
          (orderId != null
                  ? OrderThreadRoute(orderId: orderId)
                  : ChatRoute(id: c.id))
              .push<void>(context),
        );
      },
    );
  }
}

class _RequestsBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppBannerRow(
      title: l10n.messagesPaymentsTitle,
      message: l10n.messagesPaymentsBody,
      icon: AppIcons.bell,
    );
  }
}
