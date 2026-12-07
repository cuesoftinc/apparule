import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/underline_select.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_launch.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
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
    final viewer = ref.watch(liveViewerProvider);
    final notDesigner = viewer.value != null && !viewer.value!.isDesigner;
    final wide = LiveLayout.wide(context);
    if (wide && (notDesigner || _denied == _Denied.designer)) {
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
    if (notDesigner || _denied == _Denied.designer) {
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
      return LiveFormPage(
        title: l10n.goLiveTitle,
        media: const SizedBox.shrink(),
        fields: const <Widget>[_SetupSkeleton(scrolls: false)],
        action: Button(
          label: l10n.goLiveStart,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: null,
        ),
      );
    }
    if (loading) {
      return LivePage(
        title: l10n.goLiveTitle,
        body: const _SetupSkeleton(),
        actions: <Widget>[
          Button(
            label: l10n.goLiveStart,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: null,
          ),
        ],
      );
    }
    final start = Button(
      label: l10n.goLiveStart,
      expand: true,
      onPressed: _ready ? () => unawaited(_goLive()) : null,
    );
    if (wide) {
      return LiveFormPage(
        title: l10n.goLiveTitle,
        portraitMediaShare: 0.5,
        media: _Preview(
          service: _broadcast,
          ready: _ready,
          flipLabel: l10n.goLiveFlip,
          onFlip: _ready ? () => unawaited(_broadcast.flip()) : null,
          fill: true,
        ),
        notice: _cameraDenied || _failure != null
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
            : null,
        fields: <Widget>[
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
          Builder(
            builder: (context) {
              final looks = ref.watch(ownLooksProvider).value ?? const <Post>[];
              final chosen = looks.where((p) => p.id == _lookId).firstOrNull;
              return UnderlineSelect(
                label: l10n.goLivePinned,
                value: chosen == null ? null : lookLabel(chosen),
                hintText: l10n.goLivePinnedHint,
                onPressed: looks.isEmpty
                    ? null
                    : () => unawaited(_pickLook(looks)),
              );
            },
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              _SwitchRow(
                icon: AppIcons.comment,
                label: l10n.goLiveComments,
                value: _allowComments,
                onChanged: (v) => setState(() => _allowComments = v),
              ),
              Text(
                l10n.goLiveNote,
                style: context.appType.caption.copyWith(
                  color: context.appColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
        action: start,
      );
    }
    return LivePage(
      title: l10n.goLiveTitle,
      body: ListView(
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
          if (_cameraDenied || _failure != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
              child: AppBannerRow(
                tone: BannerTone.error,
                icon: AppIcons.alertCircle,
                title: _cameraDenied
                    ? l10n.goLiveCameraErrorTitle
                    : l10n.goLiveSetupErrorTitle,
                message: _cameraDenied ? l10n.goLiveCameraErrorBody : _failure!,
                actionLabel: _cameraDenied ? l10n.liveRetry : null,
                onAction: _cameraDenied ? () => unawaited(_prepare()) : null,
              ),
            ),
          _Preview(
            service: _broadcast,
            ready: _ready,
            flipLabel: l10n.goLiveFlip,
            onFlip: _ready ? () => unawaited(_broadcast.flip()) : null,
          ),
          const SizedBox(height: AppSpaceTokens.s12),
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
              return UnderlineSelect(
                label: l10n.goLivePinned,
                value: chosen == null ? null : lookLabel(chosen),
                hintText: l10n.goLivePinnedHint,
                onPressed: looks.isEmpty
                    ? null
                    : () => unawaited(_pickLook(looks)),
              );
            },
          ),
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
        ],
      ),
      actions: <Widget>[start],
    );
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
        allowComments: _allowComments,
      );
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
        } else {
          _failure = context.l10n.liveErrorBody;
        }
      });
    }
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
          Icon(icon, size: 20, color: colors.textPrimary),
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
        Positioned(
          right: AppSpaceTokens.s12,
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
                size: 18,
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

class _SetupSkeleton extends StatelessWidget {
  const _SetupSkeleton({this.scrolls = true});

  /// False inside the iPad form: the preview is its media and the form
  /// scrolls the fields itself.
  final bool scrolls;

  @override
  Widget build(BuildContext context) {
    if (!scrolls) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < 2; i++) ...<Widget>[
            const LiveBar(width: 60, height: 10),
            const SizedBox(height: AppSpaceTokens.s8),
            LayoutBuilder(
              builder: (context, box) =>
                  LiveBar(width: box.maxWidth, height: 44),
            ),
            const SizedBox(height: AppSpaceTokens.s12),
          ],
        ],
      );
    }
    return _phone();
  }

  Widget _phone() => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    children: <Widget>[
      LayoutBuilder(
        builder: (context, box) =>
            LiveBar(width: box.maxWidth, height: 200, radius: 16),
      ),
      for (var i = 0; i < 2; i++) ...<Widget>[
        const SizedBox(height: AppSpaceTokens.s12),
        const LiveBar(width: 60, height: 10),
        const SizedBox(height: AppSpaceTokens.s8),
        LayoutBuilder(
          builder: (context, box) => LiveBar(width: box.maxWidth, height: 44),
        ),
      ],
    ],
  );
}
