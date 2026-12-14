import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
    Capability.buyPromotion => AppIcons.megaphone,
    Capability.tryOnRender => AppIcons.tryOn,
    Capability.bodyViews => AppIcons.tryOn,
    Capability.pressBuyers => AppIcons.megaphone,
  };

  String unavailableTitle(AppLocalizations l10n) => switch (this) {
    Capability.uploadsImages => l10n.capabilityOffUploadsImagesTitle,
    Capability.uploadsVideo => l10n.capabilityOffUploadsVideoTitle,
    Capability.reels => l10n.capabilityOffReelsTitle,
    Capability.live => l10n.capabilityOffLiveTitle,
    Capability.adsMedia => l10n.capabilityOffAdsMediaTitle,
    Capability.realtime => l10n.capabilityOffRealtimeTitle,
    Capability.buyPromotion => l10n.capabilityOffBuyPromotionTitle,
    Capability.tryOnRender => l10n.capabilityOffTryOnRenderTitle,
    Capability.bodyViews => l10n.capabilityOffBodyViewsTitle,
    Capability.pressBuyers => l10n.capabilityOffPressBuyersTitle,
  };

  String unavailableBody(AppLocalizations l10n) => switch (this) {
    Capability.uploadsImages => l10n.capabilityOffUploadsImagesBody,
    Capability.uploadsVideo => l10n.capabilityOffUploadsVideoBody,
    Capability.reels => l10n.capabilityOffReelsBody,
    Capability.live => l10n.capabilityOffLiveBody,
    Capability.adsMedia => l10n.capabilityOffAdsMediaBody,
    Capability.realtime => l10n.capabilityOffRealtimeBody,
    Capability.buyPromotion => l10n.capabilityOffBuyPromotionBody,
    Capability.tryOnRender => l10n.capabilityOffTryOnRenderBody,
    Capability.bodyViews => l10n.capabilityOffBodyViewsBody,
    Capability.pressBuyers => l10n.capabilityOffPressBuyersBody,
  };
}

/// The phone tab bar's tabs: Reels only where the deployment runs Reels.
final Provider<List<AppTab>> shellTabsProvider = Provider<List<AppTab>>((ref) {
  final reels = ref.watch(capabilityShownProvider(Capability.reels));
  return <AppTab>[
    for (final tab in AppTab.values)
      if (tab != AppTab.reels || reels) tab,
  ];
});

/// The iPad side rail's items: Reels only where the deployment runs Reels.
final Provider<List<AdaptiveDestination>> railDestinationsProvider =
    Provider<List<AdaptiveDestination>>((ref) {
      final reels = ref.watch(capabilityShownProvider(Capability.reels));
      return <AdaptiveDestination>[
        for (final item in AdaptiveDestination.values)
          if (item != AdaptiveDestination.reels || reels) item,
      ];
    });

/// A profile's tabs: Reels only where the deployment runs Reels.
final Provider<List<ProfileTab>> profileTabsProvider =
    Provider<List<ProfileTab>>((ref) {
      final reels = ref.watch(capabilityShownProvider(Capability.reels));
      return <ProfileTab>[
        for (final tab in ProfileTab.values)
          if (tab != ProfileTab.shop &&
              tab != ProfileTab.saved &&
              (tab != ProfileTab.reels || reels))
            tab,
      ];
    });

/// A profile's tabs for the username: the deployment's tabs, and Shop when the
/// designer has a Cueprise store connected.
// ignore: specify_nonobvious_property_types
final profileTabsForProvider = Provider.family<List<ProfileTab>, String>((
  ref,
  username,
) {
  final tabs = ref.watch(profileTabsProvider);
  final shop = username.isEmpty
      ? null
      : ref.watch(shopProvider(username)).value;
  return <ProfileTab>[...tabs, if (shop?.connected ?? false) ProfileTab.shop];
});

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
            title: capability.unavailableTitle(context.l10n),
            body: capability.unavailableBody(context.l10n),
            // A sheet closes itself; a screen offers its way on or back.
            actionLabel: surface == CapabilitySurface.sheet
                ? null
                : actionLabel ?? context.l10n.storyBackHome,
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
      backLabel: surface == CapabilitySurface.screen
          ? context.l10n.screenBackLabel
          : null,
      body: body,
    );
  }
}

/// Draws [child] where the deployment runs [capability], and the quiet state
/// where it does not. [child] is not built while the part is off, so a screen
/// behind the gate loads nothing. A gate that reads what exists fails open
/// (see [CapabilityReport.shows]); a [create] gate, in front of a screen that
/// makes something new, fails closed: the bare ground while the server's
/// first answer of the session is on its way, the retry state when it could
/// not be read, and the quiet state only once the server says the part is
/// off ([CapabilityReport.answer]). A part that [Capability.failsClosed]
/// (buying promotion) is always gated as [create].
class CapabilityGate extends ConsumerWidget {
  const CapabilityGate({
    required this.capability,
    required this.child,
    this.surface = CapabilitySurface.screen,
    this.create = false,
    this.fallback,
    super.key,
  });

  final Capability capability;
  final Widget child;
  final CapabilitySurface surface;
  final bool create;

  /// The screen's own quiet state, when it offers more than the way back.
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(capabilitiesProvider);
    if (!create && !capability.failsClosed) {
      return report.shows(capability)
          ? child
          : fallback ??
                CapabilityUnavailable(capability: capability, surface: surface);
    }
    return switch (report.answer(capability)) {
      CapabilityAnswer.on => child,
      CapabilityAnswer.off =>
        fallback ??
            CapabilityUnavailable(capability: capability, surface: surface),
      CapabilityAnswer.pending => ColoredBox(
        color: context.appColors.bgSurface,
      ),
      CapabilityAnswer.unreachable => _Unreachable(surface: surface),
    };
  }
}

/// The server could not be reached to say which parts are on: one Try Again
/// that reads the report once more. A create screen, the Create menu, the
/// Ads Manager and the splash with no answer kept from an earlier run all
/// draw it, only once a read has failed; while the new read runs they draw
/// their waiting state again.
class CapabilityRetryMessage extends ConsumerWidget {
  const CapabilityRetryMessage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => StateMessage(
    kind: StateMessageKind.error,
    icon: AppIcons.alertCircle,
    title: context.l10n.copy059,
    body: context.l10n.discoverErrorBody,
    actionLabel: context.l10n.discoverErrorAction,
    onAction: () =>
        unawaited(ref.read(capabilitiesProvider.notifier).refresh()),
  );
}

/// A create screen opened before the server could say whether its part is
/// on: the [CapabilityRetryMessage] on the screen's ground.
class _Unreachable extends StatelessWidget {
  const _Unreachable({required this.surface});

  final CapabilitySurface surface;

  @override
  Widget build(BuildContext context) {
    const body = CapabilityRetryBody();
    if (surface == CapabilitySurface.sheet) return body;
    return AppScreen(
      onBack: surface == CapabilitySurface.screen
          ? () =>
                context.canPop() ? context.pop() : const HomeRoute().go(context)
          : null,
      backLabel: surface == CapabilitySurface.screen
          ? context.l10n.screenBackLabel
          : null,
      body: body,
    );
  }
}

/// What a menu of things to make draws while the server has not answered
/// this session: [rows] skeleton rows in the menu's place while a read
/// runs, the [CapabilityRetryMessage] once it failed; null once the server has
/// answered, so the menu draws its rows. A menu never says a part is off
/// before the server says so.
Widget? capabilityMenuPending(CapabilityReport report, {int rows = 1}) {
  if (report.confirmed) return null;
  if (report.answering) return _MenuSkeleton(rows: rows);
  return const CapabilityRetryMessage();
}

/// [CapabilityRetryMessage] centred in a screen's body, scrolling when the
/// text is scaled past the space.
class CapabilityRetryBody extends StatelessWidget {
  const CapabilityRetryBody({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: CapabilityRetryMessage(),
      ),
    ),
  );
}

/// The Menu Item rows as skeletons: the icon, the label and its detail line.
class _MenuSkeleton extends StatelessWidget {
  const _MenuSkeleton({required this.rows});

  final int rows;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < rows; i++)
          const SizedBox(
            height: 52,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
              child: Row(
                spacing: AppSpaceTokens.s16,
                children: <Widget>[
                  Skeleton.block(width: 24, height: 24),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s6,
                    children: <Widget>[
                      Skeleton.block(width: 96, height: 14),
                      Skeleton.block(width: 140, height: 10),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
