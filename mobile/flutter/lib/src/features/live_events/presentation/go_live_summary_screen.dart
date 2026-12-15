import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/progress.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

typedef LiveSummaryData = ({LiveStream stream, LiveSummary summary});

final FutureProviderFamily<LiveSummaryData, String> summaryProvider =
    FutureProvider.autoDispose.family<LiveSummaryData, String>((ref, id) async {
      final repo = ref.watch(liveRepositoryProvider);
      final summary = await repo.summary(id);
      final stream = await repo
          .stream(id)
          .catchError(
            (Object _) => LiveStream(
              id: id,
              host: '',
              hostName: '',
              hostAvatarAsset: '',
              title: '',
              state: LiveState.ended,
              posterAsset: '',
              watching: 0,
              peak: 0,
            ),
          );
      return (stream: stream, summary: summary);
    });

/// Go Live · Summary (Figma 419:9465 and its Loading and Error frames): who
/// went live and for how long, the viewer, comment and heart totals, the
/// replay's progress, and Post as Reel or Discard.
class GoLiveSummaryScreen extends ConsumerStatefulWidget {
  const GoLiveSummaryScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<GoLiveSummaryScreen> createState() =>
      _GoLiveSummaryScreenState();
}

class _GoLiveSummaryScreenState extends ConsumerState<GoLiveSummaryScreen> {
  /// How long the recording is waited for before the page says there is none.
  static const Duration _recordingWait = Duration(minutes: 2);

  bool _posting = false;
  bool _editing = false;
  Timer? _refresh;
  late final DateTime _opened;

  @override
  void initState() {
    super.initState();
    _opened = DateTime.now();
    final every = ref.read(liveRoomPollProvider);
    if (every > Duration.zero) {
      _refresh = Timer.periodic(every, (_) => _reread());
    }
  }

  void _reread() {
    final state = ref.read(summaryProvider(widget.id)).value?.summary.replay;
    final waiting =
        state == ReplayState.none &&
        DateTime.now().difference(_opened) < _recordingWait;
    if (waiting || state == ReplayState.processing) {
      ref.invalidate(summaryProvider(widget.id));
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  bool _waitingForRecording(LiveSummary s) =>
      s.replay == ReplayState.none &&
      !s.cut &&
      DateTime.now().difference(_opened) < _recordingWait;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final data = ref.watch(summaryProvider(widget.id));
    if (LiveLayout.wide(context) && !data.hasError) {
      return _wide(context, data.value);
    }
    return LivePage(
      title: l10n.summaryTitle,
      onBack: _leave,
      body: switch (data) {
        AsyncValue(:final value?) => _content(context, value),
        AsyncError() => LiveLoadFailed(
          title: l10n.summaryErrorTitle,
          onRetry: () => ref.invalidate(summaryProvider(widget.id)),
        ),
        _ => const _SummarySkeleton(),
      },
      actions: <Widget>[
        if (data.value case final value?)
          ..._actions(context, value.summary)
        else if (!data.hasError) ...const <Widget>[
          SkeletonButton(),
          SkeletonButton(),
        ],
      ],
    );
  }

  void _leave() => const HomeRoute().go(context);

  /// The summary across the iPad window: the stream's picture across the
  /// top in portrait (all the height the totals leave) and down the left in
  /// landscape, then the totals, the replay and Discard beside Post as Reel.
  Widget _wide(BuildContext context, LiveSummaryData? value) {
    final l10n = context.l10n;
    final buttons = value != null
        ? _actions(context, value.summary)
        : const <Widget>[SkeletonButton(), SkeletonButton()];
    return LiveMediaPage(
      title: l10n.summaryTitle,
      onBack: _leave,
      contentMaxWidth: double.infinity,
      media: value == null
          ? const SkeletonFill()
          : FocusPhoto(
              image: livePicture(
                value.stream.posterAsset,
                width: ImageWidth.card,
              ),
            ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (value == null)
            const _SummarySkeleton(scrolls: false)
          else
            ..._contentChildren(context, value, wide: true),
          const SizedBox(height: AppSpaceTokens.s24),
          LiveActionPair(buttons: buttons.reversed.toList()),
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context, LiveSummary summary) {
    final l10n = context.l10n;
    final canPost = summary.replay == ReplayState.ready && !_posting;
    final showPost =
        !summary.cut &&
        summary.replay != ReplayState.published &&
        (summary.replay != ReplayState.none || _waitingForRecording(summary));
    return <Widget>[
      if (showPost)
        Button(
          label: _posting || summary.replay == ReplayState.processing
              ? l10n.summaryPosting
              : l10n.summaryPost,
          expand: true,
          loading: _posting,
          onPressed: canPost ? () => unawaited(_post()) : null,
        ),
      if (!summary.cut &&
          summary.replay == ReplayState.published &&
          summary.replayPostId != null) ...<Widget>[
        Button(
          label: summary.replayHidden ? l10n.replayShow : l10n.replayHide,
          kind: ButtonKind.secondary,
          expand: true,
          loading: _editing,
          onPressed: _editing
              ? null
              : () => unawaited(
                  _setHidden(summary.replayPostId!, !summary.replayHidden),
                ),
        ),
        Button(
          label: l10n.replayDelete,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: _editing
              ? null
              : () => unawaited(_delete(summary.replayPostId!)),
        ),
      ],
      Button(
        label: l10n.summaryDiscard,
        kind: ButtonKind.secondary,
        expand: true,
        onPressed: _leave,
      ),
    ];
  }

  Future<void> _setHidden(String postId, bool hidden) async {
    setState(() => _editing = true);
    final ok = await runAction(
      context,
      () => ref
          .read(liveRepositoryProvider)
          .setReplayHidden(postId, hidden: hidden),
    );
    if (!mounted) return;
    setState(() => _editing = false);
    if (ok) {
      showAppToast(
        context,
        hidden ? context.l10n.replayHiddenToast : context.l10n.replayShownToast,
        kind: ToastKind.success,
      );
      ref.invalidate(summaryProvider(widget.id));
    }
  }

  Future<void> _delete(String postId) async {
    final l10n = context.l10n;
    final sure = await showConfirmSheet(
      context,
      title: l10n.replayDeleteTitle,
      body: l10n.replayDeleteBody,
      confirmLabel: l10n.replayDelete,
    );
    if (!sure || !mounted) return;
    setState(() => _editing = true);
    final ok = await runAction(
      context,
      () => ref.read(liveRepositoryProvider).deleteReplay(postId),
    );
    if (!mounted) return;
    setState(() => _editing = false);
    if (ok) {
      showAppToast(
        context,
        context.l10n.replayDeletedToast,
        kind: ToastKind.success,
      );
      ref.invalidate(summaryProvider(widget.id));
    }
  }

  Future<void> _post() async {
    setState(() => _posting = true);
    final ok = await runAction(
      context,
      () => ref.read(liveRepositoryProvider).publishReplay(widget.id),
    );
    if (!mounted) return;
    setState(() => _posting = false);
    if (ok) {
      showAppToast(
        context,
        context.l10n.summaryPosted,
        kind: ToastKind.success,
      );
      ref.invalidate(summaryProvider(widget.id));
    }
  }

  Widget _content(BuildContext context, LiveSummaryData data) => ListView(
    padding: appScrollPadding(
      context,
      const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s8,
        AppSpaceTokens.s16,
        AppSpaceTokens.s24,
      ),
    ),
    children: <Widget>[
      ..._contentChildren(context, data),
      const AppScreenTail(),
    ],
  );

  List<Widget> _contentChildren(
    BuildContext context,
    LiveSummaryData data, {
    bool wide = false,
  }) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final s = data.summary;
    final stream = data.stream;
    Widget stat(String label, String value) => SizedBox(
      width: wide ? null : 104,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppSpaceTokens.s4),
          Text(value, style: type.title.copyWith(color: colors.textPrimary)),
        ],
      ),
    );
    final stats = <Widget>[
      stat(l10n.summaryViewers, formatCount(s.unique)),
      stat(l10n.summaryPeak, formatCount(s.peak)),
      stat(l10n.summaryTimeLive, liveDuration(s.durationSeconds)),
      stat(l10n.summaryComments, formatCount(s.comments)),
      stat(l10n.summaryHearts, formatCount(s.hearts)),
      stat(l10n.summaryNewFollowers, formatCount(s.newFollowers)),
    ];
    final waiting = _waitingForRecording(s);
    final busy = s.replay == ReplayState.processing || waiting;
    final replayText = switch (s.replay) {
      ReplayState.processing => l10n.summaryProcessing,
      ReplayState.ready => l10n.summaryReplayReady,
      ReplayState.published =>
        s.replayHidden ? l10n.replayHiddenLine : l10n.summaryReplayPublished,
      ReplayState.failed => l10n.summaryReplayFailed,
      ReplayState.none =>
        waiting ? l10n.summaryProcessing : l10n.summaryReplayNone,
    };
    return <Widget>[
      if (s.cut)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
          child: Text(
            l10n.summaryCutBody,
            style: type.body.copyWith(color: colors.stateDanger),
          ),
        ),
      if (stream.hostName.isNotEmpty)
        PersonRow(
          name: stream.hostName,
          image: livePicture(stream.hostAvatarAsset, width: ImageWidth.avatar),
          meta: l10n.summaryMeta(stream.title, formatCount(s.unique)),
          horizontalInset: 0,
        ),
      const SizedBox(height: AppSpaceTokens.s24),
      if (wide)
        // The iPad totals stand in three columns across the page.
        LiveGrid(
          columns: 3,
          gap: AppSpaceTokens.s16,
          runGap: AppSpaceTokens.s24,
          children: stats,
        )
      else
        Wrap(
          spacing: AppSpaceTokens.s16,
          runSpacing: AppSpaceTokens.s24,
          children: stats,
        ),
      const SizedBox(height: AppSpaceTokens.s32),
      Row(
        children: <Widget>[
          SizedBox(
            width: 56,
            height: 72,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(context.appRadii.md),
              child: AppPhoto(
                image: livePicture(stream.posterAsset, width: ImageWidth.card),
              ),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.summaryReplay,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                Text(
                  replayText,
                  style: type.caption.copyWith(
                    color: s.replay == ReplayState.failed
                        ? colors.stateDanger
                        : colors.textSecondary,
                  ),
                ),
                if (busy)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
                    child: AppProgressBar(
                      value: context.reduceMotion ? 0.5 : null,
                    ),
                  ),
              ],
            ),
          ),
          if (s.replay == ReplayState.failed)
            Icon(AppIcons.alertCircle, color: colors.stateDanger),
        ],
      ),
    ];
  }
}

/// The summary while it loads, in the loaded page's layout: the host row,
/// six totals (three columns across on the iPad) and the replay row.
class _SummarySkeleton extends StatelessWidget {
  const _SummarySkeleton({this.scrolls = true});

  /// False beside the iPad picture, where the page scrolls the copy.
  final bool scrolls;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final wide = LiveLayout.wide(context);
    Widget stat() => SizedBox(
      width: wide ? null : 104,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SkeletonText(style: type.caption, width: 64),
          const SizedBox(height: AppSpaceTokens.s4),
          SkeletonText(style: type.title, width: 56),
        ],
      ),
    );
    final stats = <Widget>[for (var i = 0; i < 6; i++) stat()];
    final children = <Widget>[
      Row(
        children: <Widget>[
          const Skeleton(kind: SkeletonKind.avatar),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SkeletonText(style: type.bodyStrong, width: 200),
                SkeletonText(style: type.caption, width: 120),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s24),
      if (wide)
        LiveGrid(
          columns: 3,
          gap: AppSpaceTokens.s16,
          runGap: AppSpaceTokens.s24,
          children: stats,
        )
      else
        Wrap(
          spacing: AppSpaceTokens.s16,
          runSpacing: AppSpaceTokens.s24,
          children: stats,
        ),
      const SizedBox(height: AppSpaceTokens.s32),
      Row(
        children: <Widget>[
          Skeleton.block(width: 56, height: 72, radius: context.appRadii.md),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SkeletonText(style: type.bodyStrong, width: 80),
                SkeletonText(style: type.caption, width: 160),
              ],
            ),
          ),
        ],
      ),
    ];
    if (!scrolls) {
      return ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: appScrollPadding(
          context,
          const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s24,
          ),
        ),
        children: children,
      ),
    );
  }
}
