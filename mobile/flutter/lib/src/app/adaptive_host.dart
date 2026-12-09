import 'dart:async' show unawaited;

import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/capture_results_signal.dart';
import 'package:apparule/src/core/ui/adaptive/modal_depth.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The router's current path, imperative pushes included.
String adaptivePathOf(GoRouter router) {
  final config = router.routerDelegate.currentConfiguration;
  if (config.isEmpty) return '/';
  return router.routerDelegate.state.uri.path;
}

/// Wraps the router in the adaptive frame: the side rail and the content
/// column or region for medium and expanded windows, nothing for compact.
class AdaptiveHost extends ConsumerStatefulWidget {
  const AdaptiveHost({required this.router, required this.child, super.key});

  final GoRouter router;
  final Widget? child;

  @override
  ConsumerState<AdaptiveHost> createState() => _AdaptiveHostState();
}

class _AdaptiveHostState extends ConsumerState<AdaptiveHost> {
  late ValueNotifier<int> _depth;
  late ValueNotifier<bool> _results;
  String _path = '/';

  @override
  void initState() {
    super.initState();
    _depth = ref.read(modalDepthProvider);
    _results = ref.read(captureResultsProvider);
    _path = adaptivePathOf(widget.router);
    widget.router.routerDelegate.addListener(_onRoute);
    _depth.addListener(_refresh);
    _results.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_onRoute);
    _depth.removeListener(_refresh);
    _results.removeListener(_refresh);
    super.dispose();
  }

  /// The delegate notifies while it builds, so the new frame is scheduled
  /// after it.
  void _onRoute() {
    final path = adaptivePathOf(widget.router);
    if (path == _path) return;
    _path = path;
    _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final spec = adaptiveSpecFor(
      _path,
      WindowClass.of(size),
      captureResults: _results.value,
    );
    return AdaptiveFrame(
      spec: spec,
      dim: _depth.value > 0,
      rail: spec.rail
          ? _RailHost(router: widget.router, spec: spec)
          : const SizedBox.shrink(),
      modalHost: ModalHost(router: widget.router),
      child: widget.child ?? const SizedBox.shrink(),
    );
  }
}

class _RailHost extends ConsumerWidget {
  const _RailHost({required this.router, required this.spec});

  final GoRouter router;
  final AdaptiveSpec spec;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersBadge = ref.watch(ordersTabBadgeProvider).value ?? 0;
    final unreadChats = ref.watch(messagesUnreadCountProvider).value ?? 0;
    final unreadNotes =
        ref.watch(homeUnreadNotificationsProvider).value ?? false;
    final viewer = ref.watch(signedInViewerProvider).value;
    final rail = AppSideRail(
      active: spec.active,
      items: ref.watch(railDestinationsProvider),
      messagesUnread: ordersBadge > 0 || unreadChats > 0,
      notificationsUnread: unreadNotes,
      youImage: seedMediaImageOrNull(viewer?.avatarUrl),
      youName: viewer?.displayName ?? 'You',
      onMedia: spec.immersive,
      onSelect: (item) {
        final path = item.path;
        if (path != null) router.go(path);
      },
      onSelectAnchored: (item, anchor) {
        final path = item.path;
        if (path != null) {
          router.go(path);
          return;
        }
        final navigator = router.routerDelegate.navigatorKey.currentContext;
        if (navigator != null) {
          unawaited(showCreateMenu(navigator, anchor: anchor));
        }
      },
    );
    final Widget themed = spec.immersive
        ? Theme(data: AppTheme.dark(), child: rail)
        : rail;
    final pill = AppSideRail.heightFor(
      ref.watch(railDestinationsProvider).length,
    );
    final short =
        AppPlatform.resolve(context, null).isIos &&
        MediaQuery.sizeOf(context).height < pill + 2 * AdaptiveMetrics.railGap;
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        type: MaterialType.transparency,
        // The iOS pill scrolls in a window shorter than itself.
        child: short
            ? SizedBox(
                width: AdaptiveMetrics.railClearIos,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    vertical: AdaptiveMetrics.railGap,
                  ),
                  child: themed,
                ),
              )
            : themed,
      ),
    );
  }
}
