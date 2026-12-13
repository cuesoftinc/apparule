import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/block_actions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What the Report Sheet asks its caller to do next.
enum _AfterReport { done, block }

/// The reasons of the Figma Report Sheet plus Child Safety (ruling C115) and
/// the wire reason each one sends; a note names "Not fashion", which the wire
/// has no reason for. Child Safety sends minor_safety, which tops the staff
/// queue.
enum _Reason {
  notFashion(ReportReason.other, 'Not fashion'), // l10n-ok
  spamScam(ReportReason.spam, null),
  nudity(ReportReason.inappropriate, null),
  hate(ReportReason.harassment, null),
  copied(ReportReason.intellectualProperty, null),
  childSafety(ReportReason.minorSafety, null),
  somethingElse(ReportReason.other, null),
  misleadingAd(ReportReason.misleadingAd, null);

  const _Reason(this.wire, this.note);

  final ReportReason wire;
  final String? note;
}

List<_Reason> _reasonsFor(ReportSubjectKind kind) => <_Reason>[
  ..._Reason.values.where((r) => r != _Reason.misleadingAd),
  if (kind == ReportSubjectKind.ad) _Reason.misleadingAd,
];

/// Report Sheet over [subject] (D81): the six reasons, Submit Report, then
/// Sent, with Loading while it sends and Error with Try Again. [blockUsername]
/// and [blockName] add the Block action to the Sent state when the subject has
/// an account behind it; [blockLocation] and [blockImage] dress the Block
/// Confirm that follows. Returns whether that Block blocked the account, so
/// every caller ends a Report then Block exactly as its direct Block ends.
Future<bool> showReportSheet(
  BuildContext context,
  ReportSubject subject, {
  String? blockUsername,
  String? blockName,
  String? blockLocation,
  ImageProvider<Object>? blockImage,
}) async {
  final account = subject.kind == ReportSubjectKind.account;
  final username = blockUsername ?? (account ? subject.id : null);
  final name = blockName ?? username;
  final next = await Sheet.show<_AfterReport>(
    context,
    title: _title(context, subject.kind),
    bodyPadding: const EdgeInsets.fromLTRB(
      AppSpaceTokens.s16,
      AppSpaceTokens.s4,
      AppSpaceTokens.s16,
      AppSpaceTokens.s8,
    ),
    child: _ReportBody(
      subject: subject,
      blockName: username == null ? null : name,
    ),
  );
  if (next != _AfterReport.block || username == null || !context.mounted) {
    return false;
  }
  return showBlockSheet(
    context,
    username,
    displayName: name,
    location: blockLocation,
    image: blockImage,
    from: subject,
  );
}

String _title(BuildContext context, ReportSubjectKind kind) {
  final l10n = context.l10n;
  return switch (kind) {
    ReportSubjectKind.post => l10n.reportSheetTitlePost,
    ReportSubjectKind.comment ||
    ReportSubjectKind.liveComment => l10n.reportSheetTitleComment,
    ReportSubjectKind.reel => l10n.reportSheetTitleReel,
    ReportSubjectKind.story => l10n.reportSheetTitleStory,
    ReportSubjectKind.account => l10n.reportSheetTitleProfile,
    ReportSubjectKind.message => l10n.reportSheetTitleMessage,
    ReportSubjectKind.live => l10n.reportSheetTitleLive,
    ReportSubjectKind.event => l10n.reportSheetTitleEvent,
    ReportSubjectKind.conversation => l10n.reportSheetTitleConversation,
    ReportSubjectKind.ad => l10n.reportSheetTitleAd,
    ReportSubjectKind.review => l10n.reportSheetTitleReview,
  };
}

String _noun(BuildContext context, ReportSubjectKind kind) {
  final l10n = context.l10n;
  return switch (kind) {
    ReportSubjectKind.post => l10n.reportNounPost,
    ReportSubjectKind.comment ||
    ReportSubjectKind.liveComment => l10n.reportNounComment,
    ReportSubjectKind.reel => l10n.reportNounReel,
    ReportSubjectKind.story => l10n.reportNounStory,
    ReportSubjectKind.account => l10n.reportNounProfile,
    ReportSubjectKind.message => l10n.reportNounMessage,
    ReportSubjectKind.live => l10n.reportNounLive,
    ReportSubjectKind.event => l10n.reportNounEvent,
    ReportSubjectKind.conversation => l10n.reportNounConversation,
    ReportSubjectKind.ad => l10n.reportNounAd,
    ReportSubjectKind.review => l10n.reportNounReview,
  };
}

enum _Phase { choosing, sending, failed, sent }

class _ReportBody extends ConsumerStatefulWidget {
  const _ReportBody({required this.subject, required this.blockName});

  final ReportSubject subject;
  final String? blockName;

  @override
  ConsumerState<_ReportBody> createState() => _ReportBodyState();
}

class _ReportBodyState extends ConsumerState<_ReportBody> {
  _Reason? _picked;
  _Phase _phase = _Phase.choosing;
  bool _slowDown = false;

  Future<void> _submit() async {
    final reason = _picked;
    if (reason == null || _phase == _Phase.sending) return;
    setState(() => _phase = _Phase.sending);
    try {
      await ref
          .read(safetyRepositoryProvider)
          .report(widget.subject, reason.wire, detail: reason.note);
      if (mounted) setState(() => _phase = _Phase.sent);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _slowDown = isRateLimited(error);
        _phase = _Phase.failed;
      });
    }
  }

  String _label(_Reason reason) {
    final l10n = context.l10n;
    return switch (reason) {
      _Reason.notFashion => l10n.reportReasonNotFashion,
      _Reason.spamScam => l10n.reportReasonSpamScam,
      _Reason.nudity => l10n.reportReasonNudity,
      _Reason.hate => l10n.reportReasonHate,
      _Reason.copied => l10n.reportReasonCopied,
      _Reason.childSafety => l10n.reportReasonChildSafety,
      _Reason.somethingElse => l10n.reportReasonSomethingElse,
      _Reason.misleadingAd => l10n.reportReasonMisleadingAd,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final noun = _noun(context, widget.subject.kind);
    if (_phase == _Phase.sent) {
      return _Sent(
        noun: noun,
        blockName: widget.blockName,
        onDone: () => Navigator.of(context).pop(_AfterReport.done),
        onBlock: () => Navigator.of(context).pop(_AfterReport.block),
      );
    }
    final sending = _phase == _Phase.sending;
    final failed = _phase == _Phase.failed;
    final reasons = _reasonsFor(widget.subject.kind);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s14,
      children: <Widget>[
        Text(
          l10n.reportSheetIntro(noun),
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        if (failed)
          AppBannerRow(
            title: l10n.reportSheetErrorTitle,
            message: _slowDown
                ? l10n.slowDownReports
                : l10n.reportSheetErrorBody,
            icon: AppIcons.alertCircle,
            tone: BannerTone.error,
          ),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (sending)
              for (var i = 0; i < reasons.length; i++)
                const SkeletonRow(kind: SkeletonRowKind.reason)
            else
              for (final reason in reasons)
                AppChoiceRow(
                  title: _label(reason),
                  selected: _picked == reason,
                  onChanged: (_) => setState(() => _picked = reason),
                ),
          ],
        ),
        Button(
          label: failed ? l10n.reportSheetTryAgain : l10n.reportSheetSubmit,
          expand: true,
          onPressed: _picked == null || sending
              ? null
              : () => unawaited(_submit()),
        ),
      ],
    );
  }
}

class _Sent extends StatelessWidget {
  const _Sent({
    required this.noun,
    required this.blockName,
    required this.onDone,
    required this.onBlock,
  });

  final String noun;
  final String? blockName;
  final VoidCallback onDone;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        const SizedBox(height: AppSpaceTokens.s12),
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accentTint,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: 64,
              child: Icon(
                AppIcons.check,
                size: AppIconTokens.md,
                color: colors.accentPressed,
              ),
            ),
          ),
        ),
        Text(
          l10n.reportSheetSentTitle,
          textAlign: TextAlign.center,
          style: type.heading.copyWith(color: colors.textPrimary),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Text(
            l10n.reportSheetSentBody(noun),
            textAlign: TextAlign.center,
            style: type.body.copyWith(color: colors.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        Button(label: l10n.reportSheetDone, expand: true, onPressed: onDone),
        if (blockName != null)
          Button(
            label: l10n.reportSheetBlock(blockName!),
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: onBlock,
          ),
      ],
    );
  }
}

/// Block Confirm for [username]: who they are, what blocking does, Block and
/// Cancel; Blocking… while it works and an Error with Try Again. [from] is the
/// content the block was made from (the staff signal names it). Once the
/// account is blocked the shared post-block step has refreshed every screen,
/// the "You blocked @x" toast shows, and it returns `true`; a caller whose
/// screen belongs to that account then leaves it.
Future<bool> showBlockSheet(
  BuildContext context,
  String username, {
  String? displayName,
  String? location,
  ImageProvider<Object>? image,
  ReportSubject? from,
}) async {
  final name = displayName ?? username;
  final blocked =
      await Sheet.show<bool>(
        context,
        title: context.l10n.blockSheetTitle(name),
        bodyPadding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          AppSpaceTokens.s4,
          AppSpaceTokens.s16,
          AppSpaceTokens.s8,
        ),
        child: _BlockBody(
          username: username,
          name: name,
          location: location,
          image: image,
          from: from ?? ReportSubject(ReportSubjectKind.account, username),
        ),
      ) ??
      false;
  if (blocked && context.mounted) {
    showAppToast(
      context,
      context.l10n.blockedToast('@$username'),
      kind: ToastKind.success,
    );
  }
  return blocked;
}

class _BlockBody extends ConsumerStatefulWidget {
  const _BlockBody({
    required this.username,
    required this.name,
    required this.location,
    required this.image,
    required this.from,
  });

  final String username;
  final String name;
  final String? location;
  final ImageProvider<Object>? image;
  final ReportSubject from;

  @override
  ConsumerState<_BlockBody> createState() => _BlockBodyState();
}

class _BlockBodyState extends ConsumerState<_BlockBody> {
  bool _working = false;
  bool _failed = false;

  Future<void> _block() async {
    if (_working) return;
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      await ref
          .read(blockActionsProvider.notifier)
          .block(widget.username, from: widget.from);
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) {
        setState(() {
          _working = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final handle = <String>[
      '@${widget.username}',
      if (widget.location != null) widget.location!,
    ].join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s14,
      children: <Widget>[
        if (_failed)
          AppBannerRow(
            title: l10n.blockSheetErrorTitle,
            message: l10n.reportSheetErrorBody,
            icon: AppIcons.alertCircle,
            tone: BannerTone.error,
          ),
        Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Avatar(name: widget.name, image: widget.image, hairline: true),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s2,
                children: <Widget>[
                  Text(
                    widget.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    handle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        Text(
          l10n.blockSheetBody,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        Button(
          label: _failed
              ? l10n.reportSheetTryAgain
              : l10n.blockSheetAction(widget.name),
          kind: ButtonKind.destructive,
          loading: _working,
          loadingLabel: l10n.blockSheetBlocking,
          expand: true,
          onPressed: _working ? null : () => unawaited(_block()),
        ),
        Button(
          label: l10n.blockSheetCancel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}

/// Report Comment: opens the Report Sheet over comment [id] unless it is the
/// signed-in account's own (the engine refuses a report on one's own content);
/// Sent offers Block of its [author]. [live] marks a comment in a live chat.
/// Returns whether the author was blocked.
Future<bool> reportComment(
  BuildContext context, {
  required String id,
  required String author,
  bool live = false,
}) async {
  final own = await viewerOwns(ProviderScope.containerOf(context), author);
  if (own || !context.mounted) return false;
  return showReportSheet(
    context,
    ReportSubject(
      live ? ReportSubjectKind.liveComment : ReportSubjectKind.comment,
      id,
    ),
    blockUsername: author,
  );
}
