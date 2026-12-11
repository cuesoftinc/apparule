import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What the host does to a comment of the chat.
enum CommentAction { hide, mute }

/// The host's choices for [comment]: hide it, or mute its author. `null` when
/// dismissed.
Future<CommentAction?> showCommentActions(
  BuildContext context, {
  required LiveComment comment,
}) {
  final l10n = context.l10n;
  return Sheet.show<CommentAction>(
    context,
    title: comment.author,
    child: Builder(
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Text(comment.text, style: sheetContext.appType.body),
          Button(
            label: l10n.liveHostHideComment(comment.author),
            kind: ButtonKind.secondary,
            icon: AppIcons.block,
            expand: true,
            onPressed: () => Navigator.of(sheetContext).pop(CommentAction.hide),
          ),
          if (comment.authorId.isNotEmpty)
            Button(
              label: l10n.liveHostMuteViewer(comment.author),
              kind: ButtonKind.quietDanger,
              icon: AppIcons.micOff,
              expand: true,
              onPressed: () =>
                  Navigator.of(sheetContext).pop(CommentAction.mute),
            ),
        ],
      ),
    ),
  );
}

/// One look of a running order being edited.
@immutable
class OrderEntry {
  const OrderEntry({required this.postId, required this.label});

  final String postId;
  final String label;
}

/// The host's running order: the looks of the show first to last, with move
/// up, move down, remove and add from the host's own looks; Save sends it.
/// [onSave] resolves `false` when the order was not saved, and the sheet stays
/// open to say so.
Future<void> showRunningOrderSheet(
  BuildContext context, {
  required List<OrderEntry> initial,
  required Future<bool> Function(List<String> postIds) onSave,
}) => Sheet.show<void>(
  context,
  title: context.l10n.liveHostRunningOrder,
  child: _RunningOrderBody(initial: initial, onSave: onSave),
);

class _RunningOrderBody extends ConsumerStatefulWidget {
  const _RunningOrderBody({required this.initial, required this.onSave});

  final List<OrderEntry> initial;
  final Future<bool> Function(List<String> postIds) onSave;

  @override
  ConsumerState<_RunningOrderBody> createState() => _RunningOrderBodyState();
}

class _RunningOrderBodyState extends ConsumerState<_RunningOrderBody> {
  late final List<OrderEntry> _order = List<OrderEntry>.of(widget.initial);
  bool _saving = false;
  bool _failed = false;

  void _move(int from, int to) => setState(() {
    final entry = _order.removeAt(from);
    _order.insert(to, entry);
  });

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    final ok = await widget.onSave(<String>[for (final e in _order) e.postId]);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final chosen = <String>{for (final e in _order) e.postId};
    final own = ref.watch(ownLooksProvider).value ?? const <Post>[];
    final addable = <OrderEntry>[
      for (final p in own)
        if (!chosen.contains(p.id))
          OrderEntry(postId: p.id, label: lookLabel(p)),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_order.isEmpty)
          Text(
            l10n.liveHostOrderEmpty,
            style: type.body.copyWith(color: colors.textSecondary),
          ),
        for (var i = 0; i < _order.length; i++)
          Row(
            key: ValueKey<String>('order-${_order[i].postId}'),
            children: <Widget>[
              Expanded(
                child: Text(
                  _order[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong,
                ),
              ),
              AppIconButton(
                icon: AppIcons.chevronUp,
                style: AppIconButtonStyle.bare,
                size: AppIconButtonSize.s,
                semanticLabel: l10n.liveHostOrderUp(_order[i].label),
                onPressed: i == 0 ? null : () => _move(i, i - 1),
              ),
              AppIconButton(
                icon: AppIcons.chevronDown,
                style: AppIconButtonStyle.bare,
                size: AppIconButtonSize.s,
                semanticLabel: l10n.liveHostOrderDown(_order[i].label),
                onPressed: i == _order.length - 1
                    ? null
                    : () => _move(i, i + 1),
              ),
              AppIconButton(
                icon: AppIcons.trash,
                style: AppIconButtonStyle.bare,
                size: AppIconButtonSize.s,
                semanticLabel: l10n.liveHostOrderRemove(_order[i].label),
                onPressed: () => setState(() => _order.removeAt(i)),
              ),
            ],
          ),
        if (addable.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s16),
          Text(l10n.liveHostOrderAdd, style: type.bodyStrong),
          for (final entry in addable)
            Row(
              key: ValueKey<String>('add-${entry.postId}'),
              children: <Widget>[
                Expanded(
                  child: Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.body,
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.plus,
                  style: AppIconButtonStyle.bare,
                  size: AppIconButtonSize.s,
                  semanticLabel: l10n.liveHostOrderInclude(entry.label),
                  onPressed: () => setState(() => _order.add(entry)),
                ),
              ],
            ),
        ],
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
            child: Text(
              l10n.liveHostFailed,
              style: type.caption.copyWith(color: colors.stateDanger),
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.liveHostOrderSave,
          expand: true,
          loading: _saving,
          onPressed: _saving ? null : () => unawaited(_save()),
        ),
      ],
    );
  }
}
