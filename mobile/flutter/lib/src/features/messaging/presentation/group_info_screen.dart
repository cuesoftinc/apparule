import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/message_actions.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_card.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Group Info on medium and expanded windows: the Figma `Group Info` frames.
/// The page header with Back, the stacked avatars, the name and its meta
/// line, Add People, the Mute Notifications switch, the members with their
/// roles and menus, Leave Group and Report Group; Loading, Error and No
/// Access (the viewer is no longer in the group) replace the body.
class GroupInfoScreen extends ConsumerWidget {
  const GroupInfoScreen({required this.id, this.onBack, super.key});

  final String id;

  /// Replaces leaving the route: the iPad panes close the info and show the
  /// thread again.
  final VoidCallback? onBack;

  void _back(BuildContext context) {
    final back = onBack;
    if (back != null) {
      back();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final info = ref.watch(groupInfoProvider(id));
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppHeader(
              title: l10n.groupInfoTitle,
              onBack: () => _back(context),
              backLabel: l10n.chatBackLabel,
            ),
            Expanded(
              child: switch (info) {
                AsyncValue(:final value?) => _Body(
                  key: ValueKey<String>(value.id),
                  info: value,
                  onBack: () => _back(context),
                ),
                AsyncError(:final error)
                    when isNoAccess(error) || isNotFound(error) =>
                  Center(
                    child: SingleChildScrollView(
                      child: StateMessage(
                        kind: StateMessageKind.empty,
                        icon: AppIcons.lock,
                        title: l10n.groupGoneTitle,
                        body: l10n.groupGoneBody,
                        actionLabel: l10n.groupGoneAction,
                        onAction: () {
                          ref
                              .read(selectedConversationProvider.notifier)
                              .select(null);
                          ref.read(openGroupInfoProvider.notifier).open(null);
                          const MessagesRoute().go(context);
                        },
                      ),
                    ),
                  ),
                AsyncError() => Center(
                  child: SingleChildScrollView(
                    child: StateMessage(
                      kind: StateMessageKind.error,
                      icon: AppIcons.alertCircle,
                      title: l10n.groupErrorTitle,
                      body: l10n.messagesErrorBody,
                      actionLabel: l10n.messagesErrorAction,
                      onAction: () => ref.invalidate(groupInfoProvider(id)),
                    ),
                  ),
                ),
                _ => ListView(
                  physics: const NeverScrollableScrollPhysics(),
                  children: <Widget>[
                    const _InfoHeadBones(),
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

/// The loaded head as bones: the stacked avatars, the name and the meta line.
class _InfoHeadBones extends StatelessWidget {
  const _InfoHeadBones();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(
      top: AppLayoutTokens.itemGap,
      bottom: AppLayoutTokens.sectionGap,
    ),
    child: Column(
      spacing: AppLayoutTokens.itemGap,
      children: <Widget>[
        Skeleton.bone(width: 98, height: 97, circle: true),
        Skeleton.bone(width: 160, height: 14),
        Skeleton.bone(width: 220, height: 10),
      ],
    ),
  );
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.info, required this.onBack, super.key});

  final GroupInfo info;
  final VoidCallback onBack;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  late bool _muted = widget.info.muted;

  ConversationRepository get _repo => ref.read(conversationRepositoryProvider);

  void _refresh() {
    ref
      ..invalidate(groupInfoProvider(widget.info.id))
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider);
  }

  Future<void> _mute(bool value) async {
    setState(() => _muted = value);
    await runAction(
      context,
      () => _repo.setMuted(widget.info.id, muted: value),
      rollback: () => setState(() => _muted = !value),
    );
  }

  Future<void> _leave() async {
    final done = await runAction(context, () => _repo.leave(widget.info.id));
    if (!done) return;
    ref
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider);
    ref.read(selectedConversationProvider.notifier).select(null);
    ref.read(openGroupInfoProvider.notifier).open(null);
    if (mounted) const MessagesRoute().go(context);
  }

  Future<void> _memberMenu(GroupMember member) async {
    final l10n = context.l10n;
    final info = widget.info;
    final removable = info.viewerIsOwner && member.role != GroupRole.owner;
    final choice = await showMessageActions<String>(
      context,
      title: member.displayName,
      actions: <MessageActionItem<String>>[
        MessageActionItem<String>(
          icon: AppIcons.users,
          label: l10n.chatIntroAction,
          value: 'profile',
        ),
        if (removable)
          MessageActionItem<String>(
            icon: AppIcons.close,
            label: l10n.groupMemberRemove,
            value: 'remove',
            destructive: true,
          )
        else
          MessageActionItem<String>(
            icon: AppIcons.flag,
            label: l10n.chatActionReport,
            value: 'report',
            destructive: true,
          ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'profile':
        unawaited(
          PublicProfileRoute(username: member.username).push<void>(context),
        );
      case 'remove':
        final done = await runAction(
          context,
          () => _repo.removeMember(info.id, member.username),
        );
        if (done) _refresh();
      case 'report':
        // Block from Sent names the person, as every Block does; the group
        // survives a block (flows/trust-safety.md §3).
        final blocked = await showReportSheet(
          context,
          ReportSubject(ReportSubjectKind.account, member.username),
          blockName: member.displayName,
          blockImage: seedMediaImageOrNull(member.avatarAsset),
        );
        if (blocked && mounted) _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final info = widget.info;
    final head = <Widget>[
      Padding(
        padding: const EdgeInsets.only(top: AppLayoutTokens.itemGap),
        child: Center(child: _AvatarStack(info: info)),
      ),
      Padding(
        padding: const EdgeInsets.only(
          top: AppLayoutTokens.itemGap,
          left: AppLayoutTokens.pageMargin,
          right: AppLayoutTokens.pageMargin,
        ),
        child: Text(
          info.title,
          textAlign: TextAlign.center,
          style: type.heading.copyWith(color: colors.textPrimary),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppLayoutTokens.pageMargin,
          AppSpaceTokens.s4,
          AppLayoutTokens.pageMargin,
          AppLayoutTokens.sectionGap,
        ),
        child: Text(
          l10n.groupInfoMeta(info.memberCount, info.createdBy),
          textAlign: TextAlign.center,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
      ),
    ];
    final addPeople = MenuItem(
      icon: AppIcons.plus,
      label: l10n.groupAddPeople,
      onPressed: () async {
        final added = await showAddPeopleCard(
          context,
          groupId: info.id,
          current: <String>[for (final m in info.members) m.username],
        );
        if (added ?? false) _refresh();
      },
    );
    final mute = AppFlatRow.toggle(
      icon: AppIcons.bell,
      title: l10n.groupMute,
      value: _muted,
      onChanged: (value) => unawaited(_mute(value)),
    );
    final members = <Widget>[
      const SizedBox(height: AppLayoutTokens.blockGap),
      AppSectionHead(l10n.groupMembers),
      for (final member in info.members)
        _MemberLine(
          key: ValueKey<String>(member.username),
          member: member,
          ownerLabel: l10n.groupOwnerPill,
          roleLabel: member.role == GroupRole.owner
              ? l10n.groupOwnerRole
              : l10n.groupMemberRole,
          moreLabel: l10n.groupMemberMore,
          onMore: () => unawaited(_memberMenu(member)),
        ),
    ];
    final exits = <Widget>[
      const SizedBox(height: AppLayoutTokens.blockGap),
      MenuItem(
        icon: AppIcons.close,
        label: l10n.groupLeave,
        onPressed: () => unawaited(_leave()),
      ),
      MenuItem(
        icon: AppIcons.flag,
        label: l10n.groupReport,
        kind: MenuItemKind.destructive,
        onPressed: () => unawaited(
          showReportSheet(
            context,
            ReportSubject(ReportSubjectKind.conversation, info.id),
          ),
        ),
      ),
    ];
    const padding = EdgeInsets.only(bottom: AppLayoutTokens.sectionGap);
    if (context.windowClass.isCompact) {
      return ListView(
        padding: padding,
        children: <Widget>[...head, addPeople, mute, ...members, ...exits],
      );
    }
    // In an iPad pane every row runs the same width, so the switch, the
    // Owner label and each member's menu share one right edge; a wide pane
    // sets the group's controls beside its members (C84).
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < kGroupInfoColumnsMin) {
          return ListView(
            padding: padding,
            children: <Widget>[...head, addPeople, mute, ...members, ...exits],
          );
        }
        return ListView(
          padding: padding,
          children: <Widget>[
            ...head,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppLayoutTokens.sectionGap,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[addPeople, mute, ...exits],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: members,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The narrowest pane Group Info sets its controls beside its members.
const double kGroupInfoColumnsMin = 720;

class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.info});

  final GroupInfo info;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final first = info.avatarAssets.firstOrNull;
    final second = info.avatarAssets.length > 1 ? info.avatarAssets[1] : null;
    return SizedBox(
      width: 98,
      height: 97,
      child: Stack(
        children: <Widget>[
          PositionedDirectional(
            start: 0,
            top: 0,
            child: Avatar(
              name: info.title,
              size: AvatarSize.s64,
              image: seedMediaImageOrNull(first),
            ),
          ),
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colors.bgSurface, width: 2),
              ),
              child: Avatar(
                name: info.title,
                size: AvatarSize.s64,
                image: seedMediaImageOrNull(second),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberLine extends StatelessWidget {
  const _MemberLine({
    required this.member,
    required this.ownerLabel,
    required this.roleLabel,
    required this.moreLabel,
    required this.onMore,
    super.key,
  });

  final GroupMember member;
  final String ownerLabel;
  final String roleLabel;
  final String moreLabel;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: AppLayoutTokens.pageMargin,
          end: AppSpaceTokens.s4,
          top: AppSpaceTokens.s8,
          bottom: AppSpaceTokens.s8,
        ),
        child: Row(
          children: <Widget>[
            Avatar(
              name: member.displayName,
              image: seedMediaImageOrNull(member.avatarAsset),
            ),
            const SizedBox(width: AppLayoutTokens.itemGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    member.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    roleLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            if (member.role == GroupRole.owner)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppSpaceTokens.s8,
                ),
                child: Text(
                  ownerLabel,
                  style: type.label.copyWith(color: colors.textPrimary),
                ),
              ),
            AppIconButton(
              icon: AppIcons.more,
              size: AppIconButtonSize.l,
              style: AppIconButtonStyle.bare,
              semanticLabel: moreLabel,
              onPressed: onMore,
            ),
          ],
        ),
      ),
    );
  }
}
