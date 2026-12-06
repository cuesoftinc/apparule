import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/member_row.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/sheet.dart' show kModalDim, sheetCardWidth;
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The most people a group holds, the viewer included.
const int kGroupLimit = 32;

/// Opens New Message: the route on a phone, the centred card from medium
/// windows up.
Future<void> openNewMessage(BuildContext context) {
  if (context.windowClass.isCompact) {
    return const NewMessageRoute().push<void>(context);
  }
  return _show<void>(context, const PeopleCard(mode: PeopleMode.message));
}

/// Opens Add People over a group's Group Info; true when people were added.
Future<bool?> showAddPeopleCard(
  BuildContext context, {
  required String groupId,
  required List<String> current,
}) => _show<bool>(
  context,
  PeopleCard(mode: PeopleMode.add, groupId: groupId, current: current),
);

Future<T?> _show<T>(BuildContext context, Widget card) {
  return showGeneralDialog<T>(
    context: ModalHost.contextFor(context),
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: kModalDim,
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, animation, secondaryAnimation) =>
        Material(type: MaterialType.transparency, child: card),
  );
}

/// What the card is doing: starting a chat (New Message), naming a group
/// (New Group, reached from New Message) or adding people to a group.
enum PeopleMode { message, group, add }

/// The iPad New Message, New Group and Add People cards (Figma frames of the
/// same names): a 20 radius card centred on the window over the dimmed
/// Messages screen. Chosen people sit as chips, the search finds people, and
/// the list shows the people the viewer follows, with Loading, Empty and
/// Error while searching.
class PeopleCard extends ConsumerStatefulWidget {
  const PeopleCard({
    required this.mode,
    this.groupId,
    this.current = const <String>[],
    super.key,
  });

  final PeopleMode mode;

  /// Add People: the group and the usernames already in it.
  final String? groupId;
  final List<String> current;

  @override
  ConsumerState<PeopleCard> createState() => _PeopleCardState();
}

class _PeopleCardState extends ConsumerState<PeopleCard> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final List<MessagePerson> _selected = <MessagePerson>[];
  late PeopleMode _mode = widget.mode;
  bool _designersOnly = false;
  bool _working = false;
  bool _failed = false;
  bool _limited = false;

  bool get _group => _mode != PeopleMode.message;

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    super.dispose();
  }

  void _toggle(MessagePerson person) {
    setState(() {
      _failed = false;
      final at = _selected.indexWhere((p) => p.username == person.username);
      if (at >= 0) {
        _selected.removeAt(at);
      } else if (_group) {
        if (_selected.length + 1 < kGroupLimit) _selected.add(person);
      } else {
        _selected
          ..clear()
          ..add(person);
      }
    });
  }

  bool get _ready => switch (_mode) {
    PeopleMode.message => _selected.isNotEmpty,
    PeopleMode.group =>
      _selected.length >= 2 && _name.text.trim().isNotEmpty && !_limited,
    PeopleMode.add => _selected.isNotEmpty,
  };

  ConversationRepository get _repo => ref.read(conversationRepositoryProvider);

  void _refreshLists() {
    ref
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider);
  }

  Future<void> _submit() async {
    if (!_ready || _working) return;
    final usernames = <String>[for (final p in _selected) p.username];
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      switch (_mode) {
        case PeopleMode.message:
          final created = await _repo.create(usernames);
          _refreshLists();
          if (!mounted) return;
          final route = ChatRoute(id: created.id);
          Navigator.of(context).pop();
          unawaited(route.push<void>(context));
        case PeopleMode.group:
          final created = await _repo.create(usernames, title: _name.text);
          _refreshLists();
          if (!mounted) return;
          final route = ChatRoute(id: created.id);
          Navigator.of(context).pop();
          unawaited(route.push<void>(context));
        case PeopleMode.add:
          await _repo.addMembers(widget.groupId!, usernames);
          _refreshLists();
          if (!mounted) return;
          Navigator.of(context).pop(true);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        if (isNoAccess(error)) {
          _limited = true;
        } else {
          _failed = true;
        }
      });
    }
  }

  void _back() {
    if (_mode == PeopleMode.group && widget.mode == PeopleMode.message) {
      setState(() {
        _mode = PeopleMode.message;
        _failed = false;
        _limited = false;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final media = MediaQuery.of(context);
    final height = math.min<double>(600, media.size.height - 160);
    final title = switch (_mode) {
      PeopleMode.message => l10n.newMessageTitle,
      PeopleMode.group => l10n.newGroupTitle,
      PeopleMode.add => l10n.groupAddPeople,
    };
    final action = switch (_mode) {
      PeopleMode.message => l10n.newMessageChat,
      PeopleMode.group => l10n.newGroupCreate,
      PeopleMode.add => l10n.groupAddAction,
    };
    final radius = BorderRadius.circular(context.appRadii.xl);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (_working && _mode == PeopleMode.group)
          Positioned(
            top: 32,
            left: 0,
            right: 0,
            child: Center(child: AppToast(message: l10n.newGroupCreating)),
          ),
        Padding(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: sheetCardWidth(media.size),
                maxHeight: height,
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: ColoredBox(
                  color: colors.bgSurface,
                  child: Column(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpaceTokens.s16),
                        child: AppHeader(
                          title: title,
                          onBack: _back,
                          backLabel: l10n.chatBackLabel,
                          trailing: AppHeaderAction(
                            label: action,
                            onPressed: _ready && !_working
                                ? () => unawaited(_submit())
                                : null,
                          ),
                        ),
                      ),
                      Expanded(child: _body(context)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _chips(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        for (final p in _selected)
          RecipientChip(
            name: p.displayName,
            image: seedMediaImageOrNull(p.avatarAsset),
            removeLabel: l10n.newMessageRemove,
            onRemove: () => _toggle(p),
          ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final people = ref.watch(messagePeopleProvider(query));
    final message = _mode == PeopleMode.message;
    final named = _mode == PeopleMode.group;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_failed)
          AppBannerRow(
            title: l10n.newGroupErrorTitle,
            message: l10n.newGroupErrorBody,
            icon: LucideIcons.circleAlert,
            tone: BannerTone.error,
          ),
        if (_limited)
          AppBannerRow(
            title: l10n.newGroupLimitedTitle,
            message: l10n.newGroupLimitedBody,
            icon: LucideIcons.circleAlert,
            tone: BannerTone.warn,
          ),
        if (named)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              0,
            ),
            child: _NameField(
              label: l10n.newGroupName,
              controller: _name,
              enabled: !_working,
              onChanged: (_) => setState(() {}),
            ),
          ),
        if (_group)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              0,
            ),
            child: Text(
              l10n.newGroupMembers(_selected.length, kGroupLimit),
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        if (_selected.isNotEmpty && !searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              0,
            ),
            child: message
                ? Row(
                    children: <Widget>[
                      Text(
                        l10n.newMessageTo,
                        style: type.body.copyWith(color: colors.textSecondary),
                      ),
                      const SizedBox(width: AppSpaceTokens.s8),
                      Expanded(child: _chips(context)),
                    ],
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _chips(context),
                  ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
          ),
          child: SearchField(
            controller: _search,
            hint: _group ? l10n.newGroupSearchHint : l10n.newMessageSearchHint,
            onChanged: (_) => setState(() {}),
            filterLabel: l10n.newMessageFilterLabel,
            onFilter: () => setState(() => _designersOnly = !_designersOnly),
          ),
        ),
        Expanded(child: _list(context, people, searching)),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    AsyncValue<List<MessagePerson>> people,
    bool searching,
  ) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final message = _mode == PeopleMode.message;
    final query = _search.text.trim();
    return switch (people) {
      AsyncValue(:final value?) when value.isEmpty => Center(
        child: SingleChildScrollView(
          child: _group && !searching
              ? StateMessage(
                  kind: StateMessageKind.empty,
                  icon: AppIcons.users,
                  title: l10n.newGroupEmptyTitle,
                  body: l10n.newGroupEmptyBody,
                )
              : StateMessage(
                  kind: StateMessageKind.empty,
                  icon: LucideIcons.search,
                  title: l10n.newMessageEmptyTitle,
                  body: l10n.newMessageEmptyBody,
                ),
        ),
      ),
      AsyncValue(:final value?) => ListView(
        children: <Widget>[
          if (message && !searching)
            MenuItem(
              dense: true,
              icon: AppIcons.users,
              label: l10n.newMessageGroup,
              onPressed: () => setState(() => _mode = PeopleMode.group),
            ),
          if (message || searching)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
                AppSpaceTokens.s8,
              ),
              child: Text(
                searching
                    ? l10n.newMessageSearchResults
                    : l10n.newMessageFollowing,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            ),
          for (final p in value)
            if ((!_designersOnly || p.isDesigner) &&
                !widget.current.contains(p.username) &&
                !_selected.any((s) => s.username == p.username))
              MemberRow(
                key: ValueKey<String>(p.username),
                name: p.displayName,
                handle: p.isDesigner
                    ? l10n.newMessageDesigner(p.city)
                    : l10n.newMessagePerson(p.username, p.city),
                image: seedMediaImageOrNull(p.avatarAsset),
                onPressed: () => _toggle(p),
              ),
        ],
      ),
      AsyncError() => Center(
        child: SingleChildScrollView(
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: LucideIcons.circleAlert,
            title: l10n.newMessageErrorTitle,
            body: l10n.newMessageErrorBody,
            actionLabel: l10n.newMessageErrorAction,
            onAction: () => ref.invalidate(messagePeopleProvider(query)),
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
    };
  }
}

/// The Group Name field of New Group: a small label over the text and a
/// hairline under it.
class _NameField extends StatelessWidget {
  const _NameField({
    required this.label,
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ink = enabled ? colors.textPrimary : colors.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: type.caption.copyWith(color: ink, fontWeight: FontWeight.w600),
        ),
        TextField(
          controller: controller,
          enabled: enabled,
          onChanged: onChanged,
          maxLength: 64,
          textCapitalization: TextCapitalization.words,
          style: type.body.copyWith(color: ink),
          cursorColor: colors.accentDefault,
          decoration: const InputDecoration(
            border: InputBorder.none,
            counterText: '',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: AppSpaceTokens.s16),
          ),
        ),
        ColoredBox(
          color: colors.lineHairline,
          child: const SizedBox(height: 1, width: double.infinity),
        ),
      ],
    );
  }
}
