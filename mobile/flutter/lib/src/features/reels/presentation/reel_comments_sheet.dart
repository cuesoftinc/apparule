import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/feed/presentation/comments_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The eight reactions of the Figma Reels Comments Sheet.
const List<String> _reactions = <String>[
  '❤️',
  '😂',
  '😮',
  '😍',
  '👏',
  '🔥',
  '😢',
  '🙌',
];

/// Opens the Figma `Comments Sheet` (Context Reels, 539:51744) over the Reel
/// [reelId]: a 605 dp dark sheet with the handle, the title, the comment
/// list, the eight quick reactions and the composer. Both platforms centre
/// the title; Android has the taller handle row.
Future<void> showReelCommentsSheet(
  BuildContext context, {
  required String reelId,
  required DateTime now,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true,
  backgroundColor: Colors.transparent,
  barrierColor: kModalDim,
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: ReelCommentsSheet(reelId: reelId, now: now),
  ),
);

/// The sheet body; see [showReelCommentsSheet].
class ReelCommentsSheet extends ConsumerStatefulWidget {
  const ReelCommentsSheet({
    required this.reelId,
    required this.now,
    this.platform,
    this.panel = false,
    super.key,
  });

  final String reelId;
  final DateTime now;

  /// Drawn beside the player on an expanded window, not as a sheet.
  final bool panel;
  final AppPlatform? platform;

  @override
  ConsumerState<ReelCommentsSheet> createState() => _ReelCommentsSheetState();
}

class _ReelCommentsSheetState extends ConsumerState<ReelCommentsSheet> {
  final TextEditingController _text = TextEditingController();
  final List<CommentLine> _mine = <CommentLine>[];

  CommentsSubject get _subject =>
      CommentsSubject(CommentsSubjectKind.reel, widget.reelId);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() {
      _mine.add(
        CommentLine(
          id: 'mine-${_mine.length}',
          username: ref.read(viewerPersonaProvider).username,
          name: 'You',
          avatar: null,
          text: body,
          at: widget.now,
          likes: 0,
        ),
      );
      _text.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final l10n = context.l10n;
    final ios = AppPlatform.resolve(context, widget.platform).isIos;
    final media = MediaQuery.of(context);
    final comments = ref.watch(commentsForProvider(_subject));
    final lines = comments.value;
    final height = media.size.height * 0.85 < 605
        ? media.size.height * 0.85
        : 605.0;
    final bottomPad = media.padding.bottom > 24 ? media.padding.bottom : 24.0;
    // From medium windows up the sheet is a centred 540 card with every
    // corner round; on an expanded window the panel beside the player.
    final card = !widget.panel && context.windowClass.hasRail;
    final radius = widget.panel || card
        ? BorderRadius.circular(32)
        : BorderRadius.vertical(top: Radius.circular(context.appRadii.xl));
    Widget framed(Widget child) => widget.panel
        ? child
        : Align(
            alignment: card ? Alignment.center : Alignment.bottomCenter,
            child: SizedBox(
              height: height,
              width: card ? 540 : null,
              child: child,
            ),
          );
    return framed(
      ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: colors.bgImmersive,
          child: Column(
            children: <Widget>[
              if (!widget.panel && !card)
                SizedBox(
                  height: ios ? 28 : 48,
                  child: Center(
                    child: Container(
                      width: ios ? 36 : 32,
                      height: ios ? 5 : 4,
                      decoration: BoxDecoration(
                        color: colors.lineStrong,
                        borderRadius: BorderRadius.circular(
                          context.appRadii.full,
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s8,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    l10n.reelsCommentsTitle,
                    textAlign: TextAlign.center,
                    style: type.heading.copyWith(color: colors.textPrimary),
                  ),
                ),
              ),
              Expanded(
                child: switch (comments) {
                  AsyncValue(:final value?)
                      when value.isEmpty && _mine.isEmpty =>
                    Center(
                      child: StateMessage(
                        kind: StateMessageKind.empty,
                        icon: EmptyStateKind.comments.icon,
                        title: EmptyStateKind.comments.title,
                        body: EmptyStateKind.comments.body,
                      ),
                    ),
                  AsyncValue(:final value?) => _list(context, <CommentLine>[
                    ...value,
                    ..._mine,
                  ]),
                  AsyncError() => Center(
                    child: StateMessage(
                      kind: StateMessageKind.error,
                      icon: LucideIcons.circleAlert,
                      title: l10n.reelsCommentsError,
                      body: l10n.reelsErrorBody,
                      actionLabel: l10n.homeTryAgain,
                      onAction: () =>
                          ref.invalidate(commentsForProvider(_subject)),
                    ),
                  ),
                  _ => const _CommentsLoading(),
                },
              ),
              if (lines != null && (lines.isNotEmpty || _mine.isNotEmpty))
                SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s16,
                    ),
                    child: QuickReactions(
                      reactions: _reactions,
                      emojiSize: 20,
                      onReact: (emoji) {
                        _text.text = '${_text.text}$emoji';
                        _text.selection = TextSelection.collapsed(
                          offset: _text.text.length,
                        );
                      },
                    ),
                  ),
                ),
              _Composer(controller: _text, onSend: _send),
              SizedBox(height: widget.panel || card ? 0 : bottomPad),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<CommentLine> rows) {
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        return CommentRow(
          name: row.name,
          image: row.avatar,
          text: row.text,
          age: formatAgo(row.at, now: widget.now),
          surface: CommentSurface.reels,
          kind: row.isAuthor
              ? CommentKind.author
              : row.parentId == null
              ? CommentKind.comment
              : CommentKind.reply,
          indent: row.parentId != null,
          likeCount: row.likes == 0 ? null : formatCount(row.likes),
        );
      },
    );
  }
}

/// Loading: three placeholder rows, a ring and two lines each.
class _CommentsLoading extends StatelessWidget {
  const _CommentsLoading();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[_LoadingRow(), _LoadingRow(), _LoadingRow()],
      ),
    );
  }
}

class _LoadingRow extends StatelessWidget {
  const _LoadingRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      child: Row(
        children: <Widget>[
          Skeleton.block(width: 44, height: 44, round: true),
          SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(width: double.infinity, height: 12),
                Skeleton.block(width: 140, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The composer: the viewer's avatar, a 44 dp pill field and Send.
class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.onSend});

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 8),
        child: Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.textOnMedia.withValues(alpha: 0.16),
                shape: BoxShape.circle,
                border: Border.all(color: colors.lineHairline),
              ),
              child: Icon(AppIcons.user, size: 19, color: colors.textOnMedia),
            ),
            Expanded(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colors.glassRim),
                ),
                child: TextField(
                  controller: controller,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  cursorColor: colors.accentDefault,
                  style: type.body.copyWith(color: colors.textOnMedia),
                  decoration: InputDecoration.collapsed(
                    hintText: context.l10n.reelsCommentsPlaceholder,
                    hintStyle: type.body.copyWith(
                      color: colors.textOnMediaSoft,
                    ),
                  ),
                ),
              ),
            ),
            AppTapArea(
              onPressed: onSend,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: context.l10n.reelsCommentsSend,
              builder: (context, state) => SizedBox.square(
                dimension: 44,
                child: Center(
                  child: Icon(
                    AppIcons.messages,
                    size: 24,
                    color: colors.textOnMedia,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
