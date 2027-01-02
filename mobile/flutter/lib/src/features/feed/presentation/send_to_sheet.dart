import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/recipient_chip.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_card.dart'
    show LineField;
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// What the Send To sheet shares: a post (sent as a card) or a reel (sent as
/// its link), with the designer pinned first.
class ShareTarget {
  const ShareTarget({
    required this.id,
    required this.link,
    this.designer,
    this.reportKind = ReportSubjectKind.post,
    this.sendsCard = true,
  });

  final String id;

  /// The public permalink Share Link sends to outside apps.
  final String link;

  /// The designer: pinned first and listed once; null when it cannot be
  /// read, which pins no one.
  final MessagePerson? designer;

  /// What Report Post reports; null offers no report (a reel reports from
  /// its own menu).
  final ReportSubjectKind? reportKind;

  /// True when the chat message is a Shared Look card; false sends the link.
  final bool sendsCard;

  /// The same share with nobody pinned (the viewer's own post).
  ShareTarget withoutDesigner() => ShareTarget(
    id: id,
    link: link,
    reportKind: reportKind,
    sendsCard: sendsCard,
  );
}

/// The people list scrolls inside this height so the links, or the note and
/// Send, stay in view under it.
const double _listMax = 300;

enum _Outside { link, measurements, report }

/// Send To (C80, Figma "Send To"): the in-app send first, like Instagram. A
/// people picker with the designer pinned first sends the look as a card in
/// each chosen person's chat; Share Link, Share Link + My Measurements and
/// Report Post stay below for outside apps. A bottom sheet under 600 wide, a
/// centred card from 600. [onShared] counts the share once something went
/// out. True when the viewer blocked the author from Report.
Future<bool> showSendToSheet(
  BuildContext context,
  WidgetRef ref,
  ShareTarget target, {
  required Future<void> Function() onShared,
}) async {
  final designer = target.designer;
  final own =
      designer != null &&
      await viewerOwns(ProviderScope.containerOf(context), designer.username);
  if (!context.mounted) return false;
  final l10n = context.l10n;
  final outside = await Sheet.show<_Outside>(
    context,
    title: l10n.sendToTitle,
    compactHead: true,
    bodyPadding: EdgeInsets.zero,
    child: SendToBody(
      target: own ? target.withoutDesigner() : target,
      own: own,
      onShared: onShared,
    ),
  );
  if (outside == null || !context.mounted) return false;
  switch (outside) {
    case _Outside.link:
      unawaited(onShared());
      await shareText(context, target.link, l10n.feedShareCopied);
    case _Outside.measurements:
      unawaited(onShared());
      await _shareWithMeasurements(context, ref, target.link);
    case _Outside.report:
      return showReportSheet(
        context,
        ReportSubject(target.reportKind ?? ReportSubjectKind.post, target.id),
        blockUsername: designer?.username,
        blockName: designer?.displayName,
      );
  }
  return false;
}

/// The platform share sheet; environments without one (widget tests, desktop
/// hosts) copy the text and confirm with the snack.
Future<void> shareText(
  BuildContext context,
  String text,
  String copiedSnack,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final origin = shareOrigin(context);
  try {
    await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: origin),
    );
  } on Object {
    await Clipboard.setData(ClipboardData(text: text));
    showAppToastOn(messenger, copiedSnack, kind: ToastKind.success);
  }
}

Future<void> _shareWithMeasurements(
  BuildContext context,
  WidgetRef ref,
  String link,
) async {
  final l10n = context.l10n;
  final copied = l10n.feedShareCopiedWithMeasurements;
  var text = link;
  try {
    final sessions = await ref
        .read(measurementRepositoryProvider)
        .vaultSessions();
    final latest = latestMeasurements(sessions);
    if (latest.isNotEmpty) {
      text = '$text\n\n${measurementsShareText(latest, l10n)}';
    }
  } on Object {
    // vault unavailable — share the link alone
  }
  if (!context.mounted) return;
  await shareText(context, text, copied);
}

/// The Send To sheet's content.
class SendToBody extends ConsumerStatefulWidget {
  const SendToBody({
    required this.target,
    required this.own,
    required this.onShared,
    super.key,
  });

  final ShareTarget target;

  /// The viewer's own post: Report Post is not offered.
  final bool own;
  final Future<void> Function() onShared;

  @override
  ConsumerState<SendToBody> createState() => _SendToBodyState();
}

class _SendToBodyState extends ConsumerState<SendToBody> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _note = TextEditingController();
  final List<MessagePerson> _selected = <MessagePerson>[];
  bool _designersOnly = false;
  bool _sending = false;
  bool _failed = false;

  @override
  void dispose() {
    _search.dispose();
    _note.dispose();
    super.dispose();
  }

  void _toggle(MessagePerson person) {
    setState(() {
      final at = _selected.indexWhere((p) => p.username == person.username);
      if (at >= 0) {
        _selected.removeAt(at);
      } else {
        _selected.add(person);
      }
    });
  }

  /// One direct chat per person: the card, then the note when there is one.
  /// A person the send failed for stays chosen so Send tries them again.
  Future<void> _send() async {
    if (_selected.isEmpty || _sending) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final l10n = context.l10n;
    final repo = ref.read(conversationRepositoryProvider);
    final target = widget.target;
    final note = _note.text.trim();
    final chosen = List<MessagePerson>.of(_selected);
    setState(() {
      _sending = true;
      _failed = false;
    });
    final sent = <MessagePerson>[];
    for (final person in chosen) {
      try {
        final chat = await repo.create(<String>[person.username]);
        if (target.sendsCard) {
          await repo.sendPost(chat.id, target.id);
        } else {
          await _sendText(repo, chat.id, target.link);
        }
        if (note.isNotEmpty) await _sendText(repo, chat.id, note);
        sent.add(person);
      } on Object {
        continue;
      }
    }
    if (sent.isNotEmpty) {
      ref
        ..invalidate(inboxProvider)
        ..invalidate(requestsProvider);
      unawaited(widget.onShared());
    }
    if (!mounted) return;
    if (sent.length == chosen.length) {
      navigator.pop();
      showAppToastOn(
        messenger,
        sent.length == 1
            ? l10n.sendToSentOne(sent.first.displayName)
            : l10n.sendToSentMany(sent.first.displayName, sent.length - 1),
        kind: ToastKind.success,
      );
      return;
    }
    setState(() {
      _sending = false;
      _failed = true;
      _selected.removeWhere(sent.contains);
    });
  }

  /// A text message that did not go out is a failure, not a quiet failed row.
  Future<void> _sendText(
    ConversationRepository repo,
    String chatId,
    String text,
  ) async {
    final message = await repo.send(chatId, text);
    if (message.state == MessageState.failed) throw StateError('Send failed');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final people = ref.watch(messagePeopleProvider(query));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_failed)
          AppBannerRow(
            message: l10n.sendToFailed,
            icon: AppIcons.alertCircle,
            tone: BannerTone.error,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppLayoutTokens.pageMargin,
            AppSpaceTokens.s4,
            AppLayoutTokens.pageMargin,
            AppSpaceTokens.s8,
          ),
          child: SearchField(
            controller: _search,
            hint: l10n.sendToSearchHint,
            onChanged: (_) => setState(() {}),
            filterLabel: l10n.newMessageFilterLabel,
            onFilter: () => setState(() => _designersOnly = !_designersOnly),
          ),
        ),
        if (_selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
            ),
            child: Wrap(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final p in _selected)
                  RecipientChip(
                    name: p.displayName,
                    image: seedMediaImageOrNull(
                      p.avatarAsset,
                      width: ImageWidth.avatar,
                    ),
                    removeLabel: l10n.sendToRemove,
                    onRemove: _sending ? null : () => _toggle(p),
                  ),
              ],
            ),
          ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _listMax),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: _rows(context, people, searching),
          ),
        ),
        const AppDivider(),
        if (_selected.isNotEmpty)
          _sendFooter(context)
        else
          _outsideRows(context),
      ],
    );
  }

  /// The pinned designer, then the people the viewer follows (the designer
  /// listed once); while searching, only the matches.
  List<Widget> _rows(
    BuildContext context,
    AsyncValue<List<MessagePerson>> people,
    bool searching,
  ) {
    final l10n = context.l10n;
    final designer = widget.target.designer;
    final pin = !searching && designer != null;
    Widget head(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s12,
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s4,
      ),
      child: Text(
        text,
        style: context.appType.bodyStrong.copyWith(
          color: context.appColors.textPrimary,
        ),
      ),
    );
    Widget row(MessagePerson p, {required bool pinned}) => PersonRow(
      key: ValueKey<String>('send-to-${p.username}'),
      name: p.displayName,
      meta: pinned
          ? (p.city.isEmpty
                ? l10n.sendToDesigner
                : l10n.newMessageDesigner(p.city))
          : (p.city.isEmpty
                ? '@${p.username}'
                : l10n.newMessagePerson(p.username, p.city)),
      image: seedMediaImageOrNull(p.avatarAsset, width: ImageWidth.avatar),
      selected: _selected.any((s) => s.username == p.username),
      trailing: PersonCheck(
        selected: _selected.any((s) => s.username == p.username),
      ),
      onPressed: _sending ? null : () => _toggle(p),
    );
    final value = people.value;
    if (value == null) {
      if (people.hasError) {
        return <Widget>[
          if (pin) head(l10n.sendToDesigner),
          if (pin) row(designer, pinned: true),
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
              title: l10n.sendToLoadFailed,
              actionLabel: l10n.newMessageErrorAction,
              onAction: () =>
                  ref.invalidate(messagePeopleProvider(_search.text.trim())),
            ),
          ),
        ];
      }
      return <Widget>[
        if (pin) head(l10n.sendToDesigner),
        if (pin) row(designer, pinned: true),
        for (var i = 0; i < 3; i++)
          const SkeletonRow(kind: SkeletonRowKind.person),
      ];
    }
    final others = <MessagePerson>[
      for (final p in value)
        if (p.username != designer?.username &&
            (!_designersOnly || p.isDesigner))
          p,
    ];
    if (searching) {
      final matches = <MessagePerson>[
        if (designer != null && _matches(designer, _search.text)) designer,
        ...others,
      ];
      if (matches.isEmpty) {
        return <Widget>[
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Text(
              l10n.sendToEmpty,
              style: context.appType.body.copyWith(
                color: context.appColors.textSecondary,
              ),
            ),
          ),
        ];
      }
      return <Widget>[
        for (final p in matches)
          row(p, pinned: p.username == designer?.username),
      ];
    }
    return <Widget>[
      if (designer != null) head(l10n.sendToDesigner),
      if (designer != null) row(designer, pinned: true),
      if (others.isNotEmpty && designer != null) head(l10n.sendToFollowing),
      for (final p in others) row(p, pinned: false),
    ];
  }

  bool _matches(MessagePerson p, String query) {
    final needle = query.trim().toLowerCase();
    return p.displayName.toLowerCase().contains(needle) ||
        p.username.toLowerCase().contains(needle);
  }

  Widget _sendFooter(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s8,
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LineField(
            label: l10n.sendToNote,
            hint: l10n.sendToNoteHint,
            controller: _note,
            enabled: !_sending,
            maxLength: 1000,
            onChanged: (_) {},
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          Button(
            label: l10n.sendToSend,
            expand: true,
            loading: _sending,
            onPressed: _sending ? null : () => unawaited(_send()),
          ),
        ],
      ),
    );
  }

  Widget _outsideRows(BuildContext context) {
    final l10n = context.l10n;
    void pick(_Outside outside) => Navigator.of(context).pop(outside);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MenuItem(
          dense: true,
          icon: AppIcons.link,
          label: l10n.shareLinkOnly,
          onPressed: () => pick(_Outside.link),
        ),
        MenuItem(
          dense: true,
          icon: AppIcons.ruler,
          label: l10n.shareLinkWithMeasurements,
          onPressed: () => pick(_Outside.measurements),
        ),
        if (!widget.own && widget.target.reportKind != null)
          MenuItem(
            dense: true,
            icon: AppIcons.flag,
            label: l10n.postOptionsReport,
            kind: MenuItemKind.destructive,
            onPressed: () => pick(_Outside.report),
          ),
      ],
    );
  }
}
