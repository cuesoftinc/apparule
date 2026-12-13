import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_launch.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Go Live · Setup (Figma 419:8701 and its Loading, Error and No Access
/// frames): the camera preview with a flip control, the stream's title, the
/// 4 hour and no-signal note, and Go Live. Designers aged 18 and over host;
/// everyone else sees why they cannot.
class GoLiveScreen extends ConsumerStatefulWidget {
  const GoLiveScreen({super.key});

  @override
  ConsumerState<GoLiveScreen> createState() => _GoLiveScreenState();
}

enum _Denied { none, designer, paused }

class _GoLiveScreenState extends ConsumerState<GoLiveScreen> {
  final TextEditingController _title = TextEditingController();
  bool _cameraDenied = false;
  bool _ready = false;
  bool _starting = false;
  bool _titleMissing = false;
  String? _lookId;
  Event? _ticketedEvent;
  bool _allowComments = true;
  _Denied _denied = _Denied.none;
  String? _pausedUntil;
  String? _failure;
  late final BroadcastService _broadcast;

  @override
  void initState() {
    super.initState();
    _broadcast = ref.read(broadcastServiceProvider);
    unawaited(_prepare());
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    setState(() {
      _cameraDenied = false;
      _ready = false;
    });
    try {
      await _broadcast.prepare();
      if (mounted) setState(() => _ready = true);
    } on BroadcastPermissionDeniedException {
      if (mounted) setState(() => _cameraDenied = true);
    } on Object {
      if (mounted) setState(() => _cameraDenied = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewer = ref.watch(signedInViewerProvider);
    final access = ref.watch(hostAccessProvider);
    // The API's whole rule: a designer or organiser account aged 18 and over.
    final cannotHost = access != null && !access.live;
    final wide = LiveLayout.wide(context);
    if (wide && (cannotHost || _denied == _Denied.designer)) {
      return LiveGatePage(
        title: l10n.goLiveTitle,
        media: const LiveAssetPhoto(LivePictures.designers),
        heading: l10n.goLiveNoAccessTitle,
        body: l10n.goLiveNoAccessBody,
        actionLabel: l10n.goLiveNoAccessAction,
        onAction: () => unawaited(const RunwaysRoute().push<void>(context)),
      );
    }
    if (wide && _denied == _Denied.paused) {
      return LiveGatePage(
        title: l10n.goLiveTitle,
        media: const LiveAssetPhoto(LivePictures.designers),
        heading: l10n.goLivePausedTitle,
        body: _pausedUntil == null
            ? l10n.goLivePausedBody
            : l10n.goLivePausedUntil(_pausedUntil!),
        actionLabel: l10n.goLiveNoAccessAction,
        onAction: () => unawaited(const RunwaysRoute().push<void>(context)),
      );
    }
    if (cannotHost || _denied == _Denied.designer) {
      return LivePage(
        title: l10n.goLiveTitle,
        body: LiveStateView.noAccess(
          title: l10n.goLiveNoAccessTitle,
          body: l10n.goLiveNoAccessBody,
          actionLabel: l10n.goLiveNoAccessAction,
          onAction: () => unawaited(const RunwaysRoute().push<void>(context)),
        ),
      );
    }
    if (_denied == _Denied.paused) {
      return LivePage(
        title: l10n.goLiveTitle,
        body: LiveStateView.noAccess(
          title: l10n.goLivePausedTitle,
          body: _pausedUntil == null
              ? l10n.goLivePausedBody
              : l10n.goLivePausedUntil(_pausedUntil!),
          actionLabel: l10n.goLiveNoAccessAction,
          onAction: () => unawaited(const RunwaysRoute().push<void>(context)),
        ),
      );
    }
    final loading = viewer.isLoading || _starting;
    if (loading && wide) {
      return LiveCardFormPage(
        title: l10n.goLiveTitle,
        card: const SkeletonFill(),
        form: const _SetupSkeleton(scrolls: false),
        action: const SkeletonPillButton(),
      );
    }
    if (loading) {
      return LivePage(
        title: l10n.goLiveTitle,
        body: const _SetupSkeleton(),
        actions: const <Widget>[SkeletonPillButton()],
      );
    }
    // A ticketed show waits for a tier; the server never refuses first.
    final ticketed = _ticketedEvent;
    final tiersReady =
        ticketed == null ||
        (ref.watch(ticketTiersProvider(ticketed.id)).value?.isNotEmpty ??
            false);
    final start = Button(
      label: l10n.goLiveStart,
      expand: true,
      onPressed: _ready && tiersReady ? () => unawaited(_goLive()) : null,
    );
    final notice = _cameraDenied || _failure != null
        ? AppBannerRow(
            tone: BannerTone.error,
            icon: AppIcons.alertCircle,
            title: _cameraDenied
                ? l10n.goLiveCameraErrorTitle
                : l10n.goLiveSetupErrorTitle,
            message: _cameraDenied ? l10n.goLiveCameraErrorBody : _failure!,
            actionLabel: _cameraDenied ? l10n.liveRetry : null,
            onAction: _cameraDenied ? () => unawaited(_prepare()) : null,
          )
        : null;
    final preview = _Preview(
      service: _broadcast,
      ready: _ready,
      flipLabel: l10n.goLiveFlip,
      onFlip: _ready ? () => unawaited(_broadcast.flip()) : null,
      fill: wide,
    );
    final fields = <Widget>[
      AppTextField(
        label: l10n.goLiveFieldTitle,
        controller: _title,
        hintText: l10n.goLiveTitleHint,
        maxLength: 80,
        textCapitalization: TextCapitalization.sentences,
        errorText: _titleMissing ? l10n.goLiveTitleHint : null,
        onChanged: (_) {
          if (_titleMissing) setState(() => _titleMissing = false);
        },
      ),
      const SizedBox(height: AppSpaceTokens.s12),
      Builder(
        builder: (context) {
          final looks = ref.watch(ownLooksProvider).value ?? const <Post>[];
          final chosen = looks.where((p) => p.id == _lookId).firstOrNull;
          return AppSelectField(
            label: l10n.goLivePinned,
            value: chosen == null ? null : lookLabel(chosen),
            hintText: l10n.goLivePinnedHint,
            onPressed: looks.isEmpty ? null : () => unawaited(_pickLook(looks)),
          );
        },
      ),
      const SizedBox(height: AppSpaceTokens.s12),
      Builder(
        builder: (context) {
          final events = _hostedEvents();
          return AppSelectField(
            label: l10n.goLiveAccess,
            value: _ticketedEvent == null
                ? l10n.goLiveAccessFree
                : l10n.goLiveAccessTicketed(_ticketedEvent!.title),
            onPressed: () => unawaited(_pickAccess(events)),
          );
        },
      ),
      if (_ticketedEvent case final event?) _TierSummary(event: event),
      const SizedBox(height: AppSpaceTokens.s8),
      _SwitchRow(
        icon: AppIcons.comment,
        label: l10n.goLiveComments,
        value: _allowComments,
        onChanged: (v) => setState(() => _allowComments = v),
      ),
      const SizedBox(height: AppSpaceTokens.s8),
      Text(
        l10n.goLiveNote,
        style: context.appType.caption.copyWith(
          color: context.appColors.textSecondary,
        ),
      ),
    ];
    if (wide) {
      return LiveCardFormPage(
        title: l10n.goLiveTitle,
        card: preview,
        form: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (notice != null) ...<Widget>[
              notice,
              const SizedBox(height: AppSpaceTokens.s12),
            ],
            ...fields,
          ],
        ),
        action: start,
      );
    }
    return LivePage(
      title: l10n.goLiveTitle,
      body: Builder(
        builder: (context) => ListView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              0,
              AppSpaceTokens.s16,
              AppSpaceTokens.s24,
            ),
          ),
          children: <Widget>[
            if (notice != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
                child: notice,
              ),
            preview,
            const SizedBox(height: AppSpaceTokens.s12),
            ...fields,
            const AppScreenTail(),
          ],
        ),
      ),
      actions: <Widget>[start],
    );
  }

  /// The host's own events a show can sell tickets through.
  List<Event> _hostedEvents() => <Event>[
    for (final e in ref.watch(hostedEventsProvider).value ?? const <Event>[])
      if (e.isHost && e.status == EventStatus.upcoming) e,
  ];

  Future<void> _pickAccess(List<Event> events) async {
    final l10n = context.l10n;
    final picked = await showAppSelectSheet<String>(
      context,
      title: l10n.goLiveAccess,
      selected: _ticketedEvent?.id ?? '',
      options: <AppSelectOption<String>>[
        AppSelectOption<String>(value: '', label: l10n.goLiveAccessFree),
        for (final e in events)
          AppSelectOption<String>(
            value: e.id,
            label: l10n.goLiveAccessTicketed(e.title),
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(
        () => _ticketedEvent = events.where((e) => e.id == picked).firstOrNull,
      );
    }
  }

  Future<void> _pickLook(List<Post> looks) async {
    final l10n = context.l10n;
    final picked = await showAppSelectSheet<String>(
      context,
      title: l10n.goLivePinned,
      selected: _lookId ?? '',
      options: <AppSelectOption<String>>[
        AppSelectOption<String>(value: '', label: l10n.goLivePinnedNone),
        for (final p in looks)
          AppSelectOption<String>(value: p.id, label: lookLabel(p)),
      ],
    );
    if (picked != null && mounted) {
      setState(() => _lookId = picked.isEmpty ? null : picked);
    }
  }

  Future<void> _goLive() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _titleMissing = true);
      return;
    }
    setState(() {
      _starting = true;
      _failure = null;
    });
    final repo = ref.read(liveRepositoryProvider);
    try {
      final stream = await repo.goLive(
        title: title,
        lookPostId: _lookId,
        eventId: _ticketedEvent?.id,
        allowComments: _allowComments,
      );
      if (_ticketedEvent != null) {
        try {
          await ref
              .read(liveScaleRepositoryProvider)
              .setAccess(stream.id, LiveAccess.ticketed);
        } on Object {
          // A stream that can't be ticketed is not left open and free.
          await repo.end(stream.id).catchError((Object _) => stream);
          rethrow;
        }
      }
      LiveIngest? ingest;
      for (var i = 0; i < 30 && mounted && ingest == null; i++) {
        ingest = await repo.ingest(stream.id);
        if (ingest == null) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      }
      if (!mounted) return;
      if (ingest == null) {
        setState(() {
          _starting = false;
          _failure = context.l10n.liveErrorBody;
        });
        return;
      }
      ref.read(broadcastLaunchProvider)
        ..streamId = stream.id
        ..ingest = ingest;
      GoLiveBroadcastRoute(id: stream.id).pushReplacement(context);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        if (error is NoAccessError) {
          _denied = error.reason == 'strike' || error.reason == 'suspended'
              ? _Denied.paused
              : _Denied.designer;
        } else if (error is ApiFailure && error.code == 'no_ticket_tiers') {
          _failure = context.l10n.goLiveNoTiers;
        } else {
          _failure = context.l10n.liveErrorBody;
        }
      });
    }
  }
}

/// The ticket tiers of the event a show sells through, with a way to edit them.
class _TierSummary extends ConsumerWidget {
  const _TierSummary({required this.event});

  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final type = context.appType;
    final colors = context.appColors;
    final tiers = ref.watch(ticketTiersProvider(event.id)).value;
    final none = tiers != null && tiers.isEmpty;
    return Padding(
      key: const Key('go-live-tiers'),
      padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
      child: Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                if (none)
                  Text(
                    l10n.goLiveNoTiersYet,
                    style: type.caption.copyWith(color: colors.textPrimary),
                  ),
                for (final t in tiers ?? const <TicketTier>[])
                  Text(
                    l10n.goLiveTierLine(
                      t.name,
                      t.priceMinor == 0
                          ? l10n.ticketFree
                          : formatMoney(t.priceMinor, currency: t.currency),
                      t.remaining,
                    ),
                    style: type.caption.copyWith(color: colors.textPrimary),
                  ),
              ],
            ),
          ),
          AppIconButton(
            icon: none ? AppIcons.plus : AppIcons.edit,
            semanticLabel: none ? l10n.goLiveAddTiers : l10n.goLiveEditTiers,
            onPressed: () =>
                unawaited(EventTicketsRoute(id: event.id).push<void>(context)),
          ),
        ],
      ),
    );
  }
}

/// An icon, a label and a switch, the shape of the Figma setup rows.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
      child: Row(
        children: <Widget>[
          const SizedBox(width: AppSpaceTokens.s16),
          Icon(icon, size: AppIconTokens.sm, color: colors.textPrimary),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Text(
              label,
              style: context.appType.body.copyWith(color: colors.textPrimary),
            ),
          ),
          AppSwitch(value: value, onChanged: onChanged, semanticLabel: label),
          const SizedBox(width: AppSpaceTokens.s8),
        ],
      ),
    );
  }
}

/// The camera preview of the setup page with its flip control.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.service,
    required this.ready,
    required this.flipLabel,
    required this.onFlip,
    this.fill = false,
  });

  final BroadcastService service;
  final bool ready;
  final String flipLabel;
  final VoidCallback? onFlip;

  /// Fills its box edge to edge (the iPad form's media) instead of the
  /// phone's rounded 361 by 200 card.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final stack = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: colors.bgRaised),
        if (ready) service.buildPreview(),
        PositionedDirectional(
          end: AppSpaceTokens.s12,
          bottom: AppSpaceTokens.s12,
          child: AppTapArea(
            onPressed: onFlip,
            radius: BorderRadius.circular(context.appRadii.full),
            semanticLabel: flipLabel,
            builder: (context, state) => Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.glassPill,
                shape: BoxShape.circle,
              ),
              child: Icon(
                AppIcons.flip,
                size: AppIconTokens.compact,
                color: colors.textOnMedia,
              ),
            ),
          ),
        ),
      ],
    );
    if (fill) return stack;
    return AspectRatio(
      aspectRatio: 361 / 200,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.appRadii.lg),
        child: stack,
      ),
    );
  }
}

/// The setup page while it loads, in the loaded page's layout: the 361:200
/// preview card, the title, pinned look and access fields, the comments
/// switch row and the note.
class _SetupSkeleton extends StatelessWidget {
  const _SetupSkeleton({this.scrolls = true});

  /// False inside the iPad form: the preview is its media and the form
  /// scrolls the fields itself.
  final bool scrolls;

  Widget _fields(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SkeletonLabeledField(labelWidth: 64),
          const SizedBox(height: AppSpaceTokens.s12),
          const SkeletonLabeledField(labelWidth: 88),
          const SizedBox(height: AppSpaceTokens.s12),
          const SkeletonLabeledField(labelWidth: 72),
          const SizedBox(height: AppSpaceTokens.s8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
            child: Row(
              children: <Widget>[
                const SizedBox(width: AppSpaceTokens.s16),
                const Skeleton.block(
                  width: AppIconTokens.sm,
                  height: AppIconTokens.sm,
                  radius: 6,
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(child: SkeletonTextBar(style: type.body)),
                const SizedBox(
                  height: AppIconButton.touchTarget,
                  child: Center(
                    child: Skeleton.block(width: 48, height: 28, radius: 14),
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s8),
              ],
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          SkeletonParagraph(style: type.caption, lines: 2),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!scrolls) return _fields(context);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
      ),
      children: <Widget>[
        AspectRatio(
          aspectRatio: 361 / 200,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(context.appRadii.lg),
            child: const SkeletonFill(),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        _fields(context),
      ],
    );
  }
}
