import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:apparule/src/features/live_events/presentation/host_live_tools.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The show's running order. A room re-reads it every few polls of its own
/// (`ref.invalidate`), and a failed read keeps the last order on screen.
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final liveLooksProvider = FutureProvider.autoDispose
    .family<List<LiveLook>, String>(
      (ref, id) => ref.watch(liveScaleRepositoryProvider).looks(id),
    );

/// `Ankara Suit · £85`, or the name alone for a look with no price.
String liveLookLabel(LiveLook look) {
  final first = look.caption.split('\n').first.trim();
  final name = first.length > 24 ? '${first.substring(0, 23)}…' : first;
  final price = look.priceMinor;
  final currency = look.currency;
  if (price == null || currency == null) return name;
  return '$name · ${formatMoney(price, currency: currency)}';
}

/// The runway's looks over a live: tap one to open the Look Sheet, with Try On
/// and Order This. A show with no running order shows [fallback] (the one look
/// its host pinned).
class LiveLookRail extends ConsumerWidget {
  const LiveLookRail({required this.streamId, this.fallback, super.key});

  final String streamId;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final looks = ref.watch(liveLooksProvider(streamId)).value;
    if (looks == null || looks.isEmpty) {
      return fallback ?? const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return Semantics(
      label: l10n.liveLooksLabel,
      child: SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: <Widget>[
            for (final look in looks)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppSpaceTokens.s8,
                ),
                child: LookTagChip(
                  label: look.current
                      ? l10n.liveLookNow(liveLookLabel(look))
                      : liveLookLabel(look),
                  onPressed: () => unawaited(
                    showLookSheet(
                      context,
                      postId: look.postId,
                      title: look.caption,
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

/// What a crowded room says: the chat narrows, the show keeps playing.
class LiveLoadNotice extends StatelessWidget {
  const LiveLoadNotice({required this.load, super.key});

  final LiveLoad load;

  @override
  Widget build(BuildContext context) {
    if (!load.crowded) return const SizedBox.shrink();
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final text = switch (load.chat) {
      LiveChatMode.closed => l10n.liveLoadClosed,
      LiveChatMode.followers => l10n.liveLoadFollowers,
      LiveChatMode.open => l10n.liveLoadBusy,
    };
    return Container(
      key: const Key('live-load-notice'),
      margin: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s12,
        vertical: AppSpaceTokens.s8,
      ),
      decoration: BoxDecoration(
        color: colors.mediaPill,
        borderRadius: BorderRadius.circular(context.appRadii.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Icon(
            AppIcons.users,
            size: AppIconTokens.small,
            color: colors.textOnMedia,
          ),
          Flexible(
            child: Text(
              text,
              style: type.caption.copyWith(color: colors.textOnMedia),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the host last did to the chat (hid a comment, muted a viewer): the
/// runway note shows it for the show with this id.
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final hostChatNoteProvider = NotifierProvider.autoDispose
    .family<HostChatNote, String?, String>(HostChatNote.new);

class HostChatNote extends Notifier<String?> {
  HostChatNote(this.id);

  final String id;

  @override
  String? build() => null;

  // A notifier's state is its own to set.
  // ignore: use_setters_to_change_properties
  void say(String? text) => state = text;
}

/// The host's controls over the broadcast: the next look, the running order,
/// a clip of the last 30 seconds.
class HostRunwayControls extends ConsumerStatefulWidget {
  const HostRunwayControls({
    required this.streamId,
    required this.startedAt,
    super.key,
  });

  final String streamId;
  final DateTime? startedAt;

  @override
  ConsumerState<HostRunwayControls> createState() => _HostRunwayControlsState();
}

class _HostRunwayControlsState extends ConsumerState<HostRunwayControls> {
  String? _note;

  /// Shows what the host just did; a later runway action replaces a chat note.
  void _say(String text) {
    if (!mounted) return;
    ref.read(hostChatNoteProvider(widget.streamId).notifier).say(null);
    setState(() => _note = text);
  }

  Future<void> _next(List<LiveLook> looks) async {
    if (looks.isEmpty) return;
    final at = looks.indexWhere((l) => l.current);
    final next = looks[(at + 1) % looks.length];
    final l10n = context.l10n;
    try {
      await ref
          .read(liveScaleRepositoryProvider)
          .showLook(widget.streamId, next.id);
      ref.invalidate(liveLooksProvider(widget.streamId));
      _say(l10n.liveHostLookShown);
    } on Object {
      _say(l10n.liveHostFailed);
    }
  }

  Future<void> _clip() async {
    final l10n = context.l10n;
    final started = widget.startedAt;
    final elapsed = started == null
        ? 0
        : DateTime.now().difference(started).inSeconds;
    final end = elapsed < 30 ? 30 : elapsed;
    try {
      await ref
          .read(liveScaleRepositoryProvider)
          .clip(widget.streamId, startS: end - 30, endS: end);
      _say(l10n.liveHostClipped);
    } on Object {
      _say(l10n.liveHostFailed);
    }
  }

  Future<void> _order(List<LiveLook> looks) async {
    final l10n = context.l10n;
    final repo = ref.read(liveScaleRepositoryProvider);
    await showRunningOrderSheet(
      context,
      initial: <OrderEntry>[
        for (final l in looks)
          OrderEntry(postId: l.postId, label: liveLookLabel(l)),
      ],
      onSave: (postIds) async {
        try {
          await repo.setLooks(widget.streamId, postIds);
          ref.invalidate(liveLooksProvider(widget.streamId));
          _say(l10n.liveHostOrderSaved);
          return true;
        } on Object {
          return false;
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final looks =
        ref.watch(liveLooksProvider(widget.streamId)).value ??
        const <LiveLook>[];
    final current = looks.where((l) => l.current).firstOrNull;
    final chat = ref.watch(hostChatNoteProvider(widget.streamId));
    final note =
        chat ??
        _note ??
        (current == null ? null : l10n.liveHostOnRunway(current.caption));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
            child: Text(
              note,
              key: const Key('runway-note'),
              style: type.caption.copyWith(color: colors.textOnMedia),
            ),
          ),
        Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            AppIconButton(
              icon: AppIcons.shirt,
              style: AppIconButtonStyle.glass,
              semanticLabel: l10n.liveHostNextLook,
              onPressed: looks.isEmpty ? null : () => unawaited(_next(looks)),
            ),
            AppIconButton(
              icon: AppIcons.grid,
              style: AppIconButtonStyle.glass,
              semanticLabel: l10n.liveHostRunningOrder,
              onPressed: () => unawaited(_order(looks)),
            ),
            AppIconButton(
              icon: AppIcons.scissors,
              style: AppIconButtonStyle.glass,
              semanticLabel: l10n.liveHostClip,
              onPressed: () => unawaited(_clip()),
            ),
          ],
        ),
      ],
    );
  }
}
