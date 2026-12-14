import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/empty_state.dart' show kHomeIndicatorZone;
import 'package:apparule/src/core/ui/flat_list.dart' show AppSectionHead;
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_card.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// New Message: the Figma `New Message` frames. Chosen recipients as chips,
/// a people search, the Create a Group row and the people you follow, with
/// Loading, Empty and Error while searching. Chat starts (or reopens) the
/// conversation.
class NewMessageScreen extends ConsumerStatefulWidget {
  const NewMessageScreen({super.key});

  @override
  ConsumerState<NewMessageScreen> createState() => _NewMessageScreenState();
}

/// The New Message route on an iPad (C84): Messages across the region with
/// the New Message card open over it, as the compose button opens it; once
/// the card closes without opening a chat, the route returns to Messages.
class NewMessageOverMessages extends StatefulWidget {
  const NewMessageOverMessages({super.key});

  @override
  State<NewMessageOverMessages> createState() => _NewMessageOverMessagesState();
}

class _NewMessageOverMessagesState extends State<NewMessageOverMessages> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open()));
  }

  Future<void> _open() async {
    if (!mounted) return;
    await openNewMessage(context);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final at = GoRouter.of(context).routerDelegate.state.uri.path;
      if (at == const NewMessageRoute().location) {
        const MessagesRoute().go(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) => const MessagesScreen();
}

class _NewMessageScreenState extends ConsumerState<NewMessageScreen> {
  final TextEditingController _search = TextEditingController();
  final List<MessagePerson> _selected = <MessagePerson>[];
  bool _group = false;
  bool _designersOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(MessagePerson person) {
    setState(() {
      final at = _selected.indexWhere((p) => p.username == person.username);
      if (at >= 0) {
        _selected.removeAt(at);
      } else if (_group) {
        _selected.add(person);
      } else {
        _selected
          ..clear()
          ..add(person);
      }
    });
  }

  Future<void> _chat() async {
    final created = await ref.read(conversationRepositoryProvider).create(
      <String>[for (final p in _selected) p.username],
    );
    ref
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider);
    if (!mounted) return;
    context.pop();
    unawaited(ChatRoute(id: created.id).push<void>(context));
  }

  @override
  Widget build(BuildContext context) {
    if (!context.windowClass.isCompact) return const NewMessageOverMessages();
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final people = ref.watch(messagePeopleProvider(query));
    return Scaffold(
      backgroundColor: colors.bgSurface,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            AppHeader(
              title: l10n.newMessageTitle,
              onBack: context.pop,
              backLabel: l10n.chatBackLabel,
              trailing: AppHeaderAction(
                label: l10n.newMessageChat,
                onPressed: _selected.isEmpty ? null : () => unawaited(_chat()),
              ),
            ),
            if (_selected.isNotEmpty && !searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppLayoutTokens.pageMargin,
                  AppLayoutTokens.itemGap,
                  AppLayoutTokens.pageMargin,
                  0,
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      l10n.newMessageTo,
                      style: type.body.copyWith(color: colors.textSecondary),
                    ),
                    const SizedBox(width: AppLayoutTokens.itemGap),
                    Expanded(
                      child: Wrap(
                        spacing: AppSpaceTokens.s8,
                        runSpacing: AppSpaceTokens.s8,
                        children: <Widget>[
                          for (final p in _selected)
                            RecipientChip(
                              name: p.displayName,
                              image: seedMediaImageOrNull(
                                p.avatarAsset,
                                width: ImageWidth.avatar,
                              ),
                              removeLabel: l10n.newMessageRemove,
                              onRemove: () => _toggle(p),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppLayoutTokens.pageMargin,
                AppLayoutTokens.itemGap,
                AppLayoutTokens.pageMargin,
                AppLayoutTokens.itemGap,
              ),
              child: SearchField(
                controller: _search,
                hint: l10n.newMessageSearchHint,
                onChanged: (_) => setState(() {}),
                filterLabel: l10n.newMessageFilterLabel,
                onFilter: () =>
                    setState(() => _designersOnly = !_designersOnly),
              ),
            ),
            Expanded(
              child: switch (people) {
                AsyncValue(:final value?) when value.isEmpty => Center(
                  child: SingleChildScrollView(
                    // The Figma home indicator zone is 40 dp: the state
                    // centres above it whatever the system inset is.
                    padding: EdgeInsets.only(
                      bottom:
                          (kHomeIndicatorZone -
                                  MediaQuery.paddingOf(context).bottom)
                              .clamp(0, kHomeIndicatorZone),
                    ),
                    child: _group && !searching
                        ? StateMessage(
                            kind: StateMessageKind.empty,
                            icon: AppIcons.users,
                            title: l10n.newGroupEmptyTitle,
                            body: l10n.newGroupEmptyBody,
                          )
                        : StateMessage(
                            kind: StateMessageKind.empty,
                            icon: AppIcons.search,
                            title: l10n.newMessageEmptyTitle,
                            body: l10n.newMessageEmptyBody,
                          ),
                  ),
                ),
                AsyncValue(:final value?) => ListView(
                  padding: appScrollPadding(context, EdgeInsets.zero),
                  children: <Widget>[
                    if (!searching)
                      MenuItem(
                        icon: AppIcons.users,
                        label: l10n.newMessageGroup,
                        onPressed: () => setState(() {
                          _group = !_group;
                          if (!_group && _selected.length > 1) {
                            _selected.removeRange(1, _selected.length);
                          }
                        }),
                      ),
                    AppSectionHead(
                      searching
                          ? l10n.newMessageSearchResults
                          : l10n.newMessageFollowing,
                    ),
                    for (final p in value)
                      if ((!_designersOnly || p.isDesigner) &&
                          (_group ||
                              !_selected.any((s) => s.username == p.username)))
                        PersonRow(
                          key: ValueKey<String>(p.username),
                          name: p.displayName,
                          meta: p.isDesigner
                              ? (p.city.isEmpty
                                    ? l10n.sendToDesigner
                                    : l10n.newMessageDesigner(p.city))
                              : (p.city.isEmpty
                                    ? '@${p.username}'
                                    : l10n.newMessagePerson(
                                        p.username,
                                        p.city,
                                      )),
                          image: seedMediaImageOrNull(
                            p.avatarAsset,
                            width: ImageWidth.avatar,
                          ),
                          selected: _group
                              ? _selected.any((s) => s.username == p.username)
                              : null,
                          trailing: _group
                              ? PersonCheck(
                                  selected: _selected.any(
                                    (s) => s.username == p.username,
                                  ),
                                )
                              : null,
                          onPressed: () => _toggle(p),
                        ),
                  ],
                ),
                AsyncError() => Center(
                  child: SingleChildScrollView(
                    child: StateMessage(
                      kind: StateMessageKind.error,
                      icon: AppIcons.alertCircle,
                      title: l10n.newMessageErrorTitle,
                      body: l10n.newMessageErrorBody,
                      actionLabel: l10n.newMessageErrorAction,
                      onAction: () =>
                          ref.invalidate(messagePeopleProvider(query)),
                    ),
                  ),
                ),
                _ => ListView(
                  physics: const NeverScrollableScrollPhysics(),
                  children: <Widget>[
                    for (var i = 0; i < 6; i++)
                      const SkeletonRow(kind: SkeletonRowKind.person),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}
