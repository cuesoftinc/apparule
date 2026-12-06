import 'dart:async' show unawaited;

import 'package:apparule/src/core/sample/sample_media.dart';
import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/modal_depth.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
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
class AdaptiveHost extends ConsumerWidget {
  const AdaptiveHost({required this.router, required this.child, super.key});

  final GoRouter router;
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final depth = ref.watch(modalDepthProvider);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[router.routerDelegate, depth]),
      builder: (context, _) {
        final size = MediaQuery.sizeOf(context);
        final spec = adaptiveSpecFor(
          adaptivePathOf(router),
          WindowClass.of(size),
        );
        return AdaptiveFrame(
          spec: spec,
          dim: depth.value > 0,
          rail: spec.rail
              ? _RailHost(router: router, spec: spec)
              : const SizedBox.shrink(),
          child: child ?? const SizedBox.shrink(),
        );
      },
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
    final persona = ref.watch(viewerPersonaProvider);
    final rail = AppSideRail(
      active: spec.active,
      messagesUnread: ordersBadge > 0 || unreadChats > 0,
      notificationsUnread: unreadNotes,
      youImage: sampleAvatar(persona.username),
      youName: persona.person.displayName,
      onMedia: spec.immersive,
      onSelect: (item) {
        final path = item.path;
        if (path != null) {
          router.go(path);
          return;
        }
        final navigator = router.routerDelegate.navigatorKey.currentContext;
        if (navigator != null) unawaited(showCreateChooser(navigator));
      },
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        type: MaterialType.transparency,
        child: spec.immersive
            ? Theme(data: AppTheme.dark(), child: rail)
            : rail,
      ),
    );
  }
}
