import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The quiet line of a part this deployment does not run: a plain fact, no
/// promise of a date, in the shared [StateMessage].
extension CapabilityCopy on Capability {
  IconData get icon => switch (this) {
    Capability.uploadsImages => AppIcons.image,
    Capability.uploadsVideo => AppIcons.video,
    Capability.reels => AppIcons.reels,
    Capability.live => AppIcons.radio,
    Capability.adsMedia => AppIcons.megaphone,
    Capability.realtime => AppIcons.radio,
  };

  String get unavailableTitle => switch (this) {
    Capability.uploadsImages => 'Photo uploads aren’t available yet',
    Capability.uploadsVideo => 'Video uploads aren’t available yet',
    Capability.reels => 'Reels aren’t available yet',
    Capability.live => 'Live isn’t available yet',
    Capability.adsMedia => 'Ads aren’t available yet',
    Capability.realtime => 'Live updates aren’t available yet',
  };

  String get unavailableBody => switch (this) {
    Capability.uploadsImages =>
      'You can still browse, message and keep your measurements.',
    Capability.uploadsVideo => 'Photos work as usual.',
    Capability.reels => 'Looks, stories and messages work as usual.',
    Capability.live => 'Events and fashion weeks work as usual.',
    Capability.adsMedia =>
      'Your existing campaigns and receipts stay as they are.',
    Capability.realtime => 'New messages show up when you open them.',
  };
}

/// Where a gate draws its quiet state.
enum CapabilitySurface {
  /// A full screen pushed over the shell: header with Back.
  screen,

  /// A tab under the shell: no header.
  tab,

  /// The body of a sheet: the state alone, with no button.
  sheet,
}

/// The quiet state of [capability], centred and scrolling when the text is
/// scaled past the space, with one way back to Home.
class CapabilityUnavailable extends StatelessWidget {
  const CapabilityUnavailable({
    required this.capability,
    this.surface = CapabilitySurface.screen,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final Capability capability;
  final CapabilitySurface surface;

  /// A screen with its own way on (capture offers tape entry) names it here;
  /// otherwise a screen offers the way back to Home.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final body = Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: StateMessage(
            kind: StateMessageKind.empty,
            icon: capability.icon,
            title: capability.unavailableTitle,
            body: capability.unavailableBody,
            // A sheet closes itself; a screen offers its way on or back.
            actionLabel: surface == CapabilitySurface.sheet
                ? null
                : actionLabel ?? 'Back to Home',
            onAction: surface == CapabilitySurface.sheet
                ? null
                : onAction ?? () => const HomeRoute().go(context),
          ),
        ),
      ),
    );
    if (surface == CapabilitySurface.sheet) return body;
    return AppScreen(
      onBack: surface == CapabilitySurface.screen
          ? () =>
                context.canPop() ? context.pop() : const HomeRoute().go(context)
          : null,
      backLabel: surface == CapabilitySurface.screen ? 'Back' : null,
      body: body,
    );
  }
}

/// Draws [child] where the deployment runs [capability] (or where that is not
/// known yet), and the quiet state where it does not. [child] is not built
/// while the part is off, so a screen behind the gate loads nothing.
class CapabilityGate extends ConsumerWidget {
  const CapabilityGate({
    required this.capability,
    required this.child,
    this.surface = CapabilitySurface.screen,
    this.fallback,
    super.key,
  });

  final Capability capability;
  final Widget child;
  final CapabilitySurface surface;

  /// The screen's own quiet state, when it offers more than the way back.
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.capabilityOn(capability)) return child;
    return fallback ??
        CapabilityUnavailable(capability: capability, surface: surface);
  }
}
