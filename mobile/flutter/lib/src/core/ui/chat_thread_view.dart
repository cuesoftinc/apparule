import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/date_divider.dart';
import 'package:apparule/src/core/ui/docked_footer.dart';
import 'package:apparule/src/core/ui/floating_composer_host.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/photo_viewer.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:material_ui/material_ui.dart';

/// One message of a thread as the view draws it: plain values, so a
/// direct chat, a group chat and an order thread share one view.
@immutable
class ChatThreadItem {
  const ChatThreadItem({
    required this.id,
    required this.side,
    required this.kind,
    required this.at,
    this.text,
    this.delivery = MessageDelivery.sent,
    this.card,
    this.storyImage,
    this.authorName,
    this.authorImage,
    this.reaction,
    this.photos = const <ImageProvider<Object>>[],
    this.quote,
    this.quoteId,
  });

  /// A photo message's pictures in order.
  final List<ImageProvider<Object>> photos;

  /// The message this one replies to and its id (the thread scrolls to it).
  final BubbleQuote? quote;
  final String? quoteId;

  final String id;

  /// The quick reaction the viewer left on this message.
  final String? reaction;
  final MessageSide side;
  final MessageKind kind;
  final DateTime at;
  final String? text;
  final MessageDelivery delivery;
  final Widget? card;
  final ImageProvider<Object>? storyImage;
  final String? authorName;
  final ImageProvider<Object>? authorImage;
}

/// ChatThreadView — the message list and composer shared by the Chat and
/// Order Thread screens. Oldest first in [items]; the view draws newest at
/// the bottom, a Date Divider per day, the avatar on the last received
/// bubble of a run, the typing bubble while [typing], and the composer.
/// Sending is optimistic at the owner: it adds an item with
/// [MessageDelivery.sending], then moves it to sent or failed; Retry calls
/// [onRetry]. [now] pins "Today" and "Yesterday".
class ChatThreadView extends StatefulWidget {
  const ChatThreadView({
    required this.items,
    required this.now,
    required this.controller,
    required this.onSend,
    required this.onCamera,
    this.showCamera = true,
    this.onLibrary,
    this.hasAttachment = false,
    this.onReply,
    this.onRetry,
    this.typing = false,
    this.composerState = AppComposerState.empty,
    this.banner,
    this.aboveComposer,
    this.onLongPress,
    this.deliveryLabels,
    this.composerHint,
    this.composerDisabledHint,
    this.showComposer = true,
    this.showDates = true,
    this.composerFocus,
    this.empty,
    this.todayLabel,
    this.yesterdayLabel,
    this.platform,
    this.older,
    this.onLoadOlder,
    this.onRetryOlder,
    super.key,
  });

  final List<ChatThreadItem> items;

  /// The paging of the messages above [items]: the older pages load as the
  /// thread is scrolled up, with the spinner or Try Again at its top. Null
  /// for a thread that is all there.
  final PagedState<Object?>? older;
  final VoidCallback? onLoadOlder;
  final VoidCallback? onRetryOlder;
  final DateTime now;
  final TextEditingController controller;
  final ValueChanged<String> onSend;
  final VoidCallback? onCamera;
  final bool showCamera;

  /// The photo-library button beside the camera; off when null.
  final VoidCallback? onLibrary;

  /// Photos waiting to be sent: the send button shows without text.
  final bool hasAttachment;

  /// A swipe on a message asks to reply to it, by its id.
  final ValueChanged<String>? onReply;
  final ValueChanged<String>? onRetry;
  final bool typing;
  final AppComposerState composerState;

  /// A strip over the list, such as a Request Banner.
  final Widget? banner;

  /// A strip between the list and the composer, such as Messaging Restricted.
  final Widget? aboveComposer;

  /// Long press on a message, by its id.
  final ValueChanged<String>? onLongPress;

  /// Delivery wording under sent bubbles; the part's English when null.
  final Map<MessageDelivery, String>? deliveryLabels;
  final String? composerHint;
  final String? composerDisabledHint;

  /// False draws no composer (a request waiting to be accepted).
  final bool showComposer;

  /// False draws no date dividers (the one message of a request).
  final bool showDates;
  final FocusNode? composerFocus;

  /// Drawn in place of the list when there are no items.
  final Widget? empty;
  final String? todayLabel;
  final String? yesterdayLabel;
  final AppPlatform? platform;

  @override
  State<ChatThreadView> createState() => _ChatThreadViewState();
}

class _ChatThreadViewState extends State<ChatThreadView> {
  final Map<String, GlobalKey> _keys = <String, GlobalKey>{};

  /// A quoted message above the loaded pages: older pages load until it is
  /// there, then the thread scrolls to it.
  String? _seeking;

  GlobalKey _keyOf(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  @override
  void didUpdateWidget(ChatThreadView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = _seeking;
    if (id == null || oldWidget.items.length == widget.items.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _seeking == id) _scrollTo(id);
    });
  }

  /// Brings the message [id] to the middle of the list.
  void _scrollTo(String id) {
    final target = _keys[id]?.currentContext;
    if (target == null) {
      final older = widget.older;
      final canLoad = older != null && older.hasMore;
      _seeking = canLoad ? id : null;
      if (canLoad && !older.loadingMore) widget.onLoadOlder?.call();
      return;
    }
    _seeking = null;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: 0.4,
        duration: context.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  String _day(DateTime at) {
    final now = widget.now;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return widget.todayLabel ?? context.l10n.chatToday;
    if (diff == 1) return widget.yesterdayLabel ?? context.l10n.chatYesterday;
    return formatMonthDay(at);
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final previous = i == 0 ? null : widget.items[i - 1];
      final next = i == widget.items.length - 1 ? null : widget.items[i + 1];
      if (widget.showDates &&
          (previous == null || !_sameLocalDay(previous.at, item.at))) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(
              top: AppLayoutTokens.itemGap,
              bottom: AppSpaceTokens.s8,
            ),
            child: DateDivider(label: _day(item.at)),
          ),
        );
      }
      final lastOfRun =
          item.side == MessageSide.received &&
          (next == null || next.side != MessageSide.received);
      rows.add(
        KeyedSubtree(
          key: _keyOf(item.id),
          child: MessageBubble(
            key: ValueKey<String>(item.id),
            side: item.side,
            kind: item.kind,
            text: item.text,
            delivery: item.delivery,
            card: item.card,
            storyImage: item.storyImage,
            showAvatar: lastOfRun,
            avatarName: item.authorName,
            avatarImage: item.authorImage,
            reaction: item.reaction,
            photos: item.photos,
            onPhotoTap: item.photos.isEmpty
                ? null
                : (i) => unawaited(
                    showPhotoViewer(context, photos: item.photos, initial: i),
                  ),
            quote: item.quote == null
                ? null
                : BubbleQuote(
                    author: item.quote!.author,
                    text: item.quote!.text,
                    deleted: item.quote!.deleted,
                    onTap: item.quoteId == null
                        ? null
                        : () => _scrollTo(item.quoteId!),
                  ),
            onReply: widget.onReply == null
                ? null
                : () => widget.onReply!(item.id),
            deliveryLabels: widget.deliveryLabels,
            onLongPress: widget.onLongPress == null
                ? null
                : () => widget.onLongPress!(item.id),
            onRetry: widget.onRetry == null
                ? null
                : () => widget.onRetry!(item.id),
          ),
        ),
      );
      // A run of one sender stays tight; a change of sender gets room.
      final changes = next != null && next.side != item.side;
      if (changes || (next == null && widget.typing)) {
        rows.add(const SizedBox(height: AppLayoutTokens.itemGap));
      }
    }
    if (widget.typing) {
      rows.add(
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppLayoutTokens.pageMargin + AppSpaceTokens.s32,
            vertical: AppSpaceTokens.s4,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TypingBubble(),
          ),
        ),
      );
    }
    final body = Column(
      children: <Widget>[
        ?widget.banner,
        Expanded(
          child: widget.items.isEmpty && widget.empty != null
              ? widget.empty!
              : LayoutBuilder(
                  builder: (context, box) {
                    // Read under the floating bar's host: its padding holds
                    // the bar (strips, keyboard) so the last bubble clears it.
                    final bottom = widget.showComposer
                        ? MediaQuery.paddingOf(context).bottom
                        : AppSpaceTokens.s8;
                    final older = widget.older;
                    // The view reads from the bottom up, so the scroll's
                    // first sliver is the bottom gap and the pages above the
                    // loaded ones come last; the reading place holds as they
                    // are added. No pull to refresh in a thread.
                    return AppRefreshScrollView(
                      reverse: true,
                      screenInsets: false,
                      padding: EdgeInsets.only(top: bottom),
                      onNearEnd:
                          older != null &&
                              older.hasMore &&
                              !older.loadingMore &&
                              older.loadMoreError == null
                          ? widget.onLoadOlder
                          : null,
                      slivers: <Widget>[
                        SliverToBoxAdapter(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: math.max(0, box.maxHeight - bottom),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: rows,
                            ),
                          ),
                        ),
                        if (older != null)
                          PagedFooter<Object?>(
                            state: older,
                            onRetry: widget.onRetryOlder ?? () {},
                            skeleton: const Column(
                              children: <Widget>[
                                SkeletonRow(
                                  kind: SkeletonRowKind.bubbleReceived,
                                ),
                                SkeletonRow(kind: SkeletonRowKind.bubbleSent),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
    if (!widget.showComposer) {
      final strip = widget.aboveComposer;
      return strip == null
          ? body
          : Column(
              children: <Widget>[
                Expanded(child: body),
                strip,
              ],
            );
    }
    final l10n = context.l10n;
    final off = widget.composerState == AppComposerState.disabled;
    final composer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayoutTokens.itemGap,
      children: <Widget>[
        ?widget.aboveComposer,
        AppComposer(
          controller: widget.controller,
          onSend: widget.onSend,
          hint: widget.composerHint ?? l10n.chatComposerHint,
          disabledHint: widget.composerDisabledHint ?? l10n.chatComposerBlocked,
          state: widget.composerState,
          hasAttachment: widget.hasAttachment,
          focusNode: widget.composerFocus,
          platform: widget.platform,
          leading: <Widget>[
            if (widget.showCamera)
              AppComposerAction(
                icon: AppIcons.camera,
                label: l10n.chatAttachCamera,
                style: AppComposerActionStyle.disc,
                onPressed: off ? null : widget.onCamera,
              ),
          ],
          trailing: <Widget>[
            if (widget.onLibrary != null)
              AppComposerAction(
                icon: AppIcons.image,
                label: l10n.chatAttachLibrary,
                onPressed: off ? null : widget.onLibrary,
              ),
          ],
        ),
      ],
    );
    // iPhone Instagram floats its DM composer as a glass pill over the thread;
    // Android Instagram docks it (captures 05, 06 and 07, 08).
    return AppPlatform.resolve(context, widget.platform).isIos
        ? FloatingComposerHost(body: body, bar: composer)
        : DockedFooterHost(body: body, footer: composer);
  }
}

bool _sameLocalDay(DateTime a, DateTime b) {
  final x = a.toLocal();
  final y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}
