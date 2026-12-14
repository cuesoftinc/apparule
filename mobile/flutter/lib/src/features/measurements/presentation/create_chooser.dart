import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/choice_card.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart'
    show capabilityMenuPending;
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart'
    show myRolesProvider;
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouteData;
import 'package:material_ui/material_ui.dart';

/// The ➕ tab's unified create chooser (M-11, canvas 548:2725): a
/// two-option Sheet on the C1b choice-card language — "Take measurements"
/// (primary, accent border) hands off to the capture entry gesture
/// (guide on first run, camera once the persisted flag is set), "Post an
/// outfit" is designer-gated: designers see the fit-data subtitle and
/// route to the C15 composer; non-designers route to C13
/// become-a-designer ("Become a designer to post").
///
/// It is the one list of things to create: the phone's sheet, the iPad
/// profile's plus and the side rail's Create all open it, so every device
/// offers the same items.
///
/// On a wide window a trigger's [anchor] opens it as a popover by that
/// control, not a card centred over the page: under it, or at its side with
/// [beside] (the side rail's plus).
Future<void> showCreateChooser(
  BuildContext context, {
  BuildContext? anchor,
  bool beside = false,
}) {
  // A role switched on elsewhere (the web) shows here without a restart.
  ProviderScope.containerOf(context).invalidate(myRolesProvider);
  if (anchor != null && !context.windowClass.isCompact) {
    return Sheet.showAnchored<void>(
      context,
      anchor: anchor,
      title: context.l10n.createChooserTitle,
      width: 400,
      beside: beside,
      child: _CreateChooserBody(host: context),
    );
  }
  return Sheet.show<void>(
    context,
    title: context.l10n.createChooserTitle,
    bodyPadding: EdgeInsets.zero,
    child: _CreateChooserBody(host: context),
  );
}

class _CreateChooserBody extends ConsumerWidget {
  const _CreateChooserBody({required this.host});

  /// The screen that opened the sheet: it outlives the sheet, so a route is
  /// pushed from it after the sheet closes.
  final BuildContext host;

  /// Closes the sheet, then runs [go] from [host]: everything a row does
  /// after the close uses the screen that opened the sheet, never the
  /// sheet's own context or ref, which die with it.
  void _open(BuildContext sheet, Future<void> Function(BuildContext) go) {
    Navigator.of(sheet).pop();
    unawaited(go(host));
  }

  /// A closed row: closes the sheet and says why on the screen beneath,
  /// with the way to the roles when a role would open it.
  void _explain(BuildContext sheet, String why, {required bool offerRoles}) {
    final messenger = ScaffoldMessenger.of(host);
    Navigator.of(sheet).pop();
    showAppToastOn(
      messenger,
      why,
      actionLabel: offerRoles ? host.l10n.rolesTitle : null,
      onAction: offerRoles
          ? () => unawaited(const RolesSettingsRoute().push<void>(host))
          : null,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The designer state flips the Post-an-outfit subtitle (M-11), read
    // from the signed-in account.
    final designer =
        ref.watch(signedInViewerProvider).value?.isDesigner ?? false;
    // Until the server answers this session, the rows that hang on it say
    // only that (never a false off); measuring needs no answer.
    final pending = capabilityMenuPending(
      ref.watch(capabilitiesProvider),
      rows: designer ? 5 : 2,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s4,
        AppSpaceTokens.s20,
        AppSpaceTokens.s20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ChoiceCard(
            icon: AppIcons.camera,
            title: l10n.createChooserMeasureTitle,
            subtitle: l10n.createChooserMeasureMeta,
            // The guide-first-run branch lives in the shared launcher.
            onTap: () => _open(context, launchCaptureFlow),
          ),
          if (pending != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            pending,
          ] else
            ..._served(context, ref, designer: designer),
        ],
      ),
    );
  }

  /// The rows that hang on what the deployment takes and who the account
  /// is, each 12 under the one before.
  List<Widget> _served(
    BuildContext context,
    WidgetRef ref, {
    required bool designer,
  }) {
    final l10n = context.l10n;
    final access = ref.watch(hostAccessProvider);
    final minor = access != null && !access.adult;
    final photos = ref.capabilityAllows(Capability.uploadsImages);
    void go(GoRouteData route) => _open(context, route.push<void>);

    final rows = <Widget>[
      // A look is offered only where the deployment takes photos.
      if (photos)
        ChoiceCard(
          icon: AppIcons.shirt,
          title: l10n.createChooserPostTitle,
          subtitle: designer
              ? l10n.createChooserPostMetaDesigner
              : l10n.createChooserPostMetaNonDesigner,
          // Designer-gated (M-11): designers compose (C15), everyone else
          // lands on become-a-designer (C13).
          onTap: () => go(
            designer ? const ComposerRoute() : const DesignerOnboardingRoute(),
          ),
        ),
      // A designer's sketch becomes a 3D garment shoppers try on.
      if (photos && designer)
        ChoiceCard(
          icon: AppIcons.sparkles,
          title: l10n.sketchTitle,
          subtitle: l10n.sketchSettingsMeta,
          onTap: () => go(const SketchStudioRoute()),
        ),
      if (access != null && access.events)
        ChoiceCard(
          icon: AppIcons.calendarPlus,
          title: l10n.organiserHostEventTitle,
          subtitle: l10n.organiserHostEventMeta,
          onTap: () => go(const MyEventsRoute()),
        ),
      // Go Live: open for designers and organisers aged 18 and over; the
      // rest read why it is closed.
      if (ref.capabilityAllows(Capability.live))
        if (access != null && access.live)
          ChoiceCard(
            icon: AppIcons.radio,
            title: l10n.organiserGoLiveTitle,
            subtitle: l10n.organiserGoLiveMeta,
            onTap: () => go(const GoLiveRoute()),
          )
        else
          Opacity(
            opacity: 0.6,
            child: ChoiceCard(
              icon: AppIcons.radio,
              title: l10n.organiserGoLiveTitle,
              subtitle: minor
                  ? l10n.organiserGoLiveMinor
                  : l10n.organiserGoLiveNeedsRole,
              // A closed row still answers a tap: it says why, and offers
              // the roles when a role would open it.
              onTap: () => _explain(
                context,
                minor
                    ? l10n.organiserGoLiveMinor
                    : l10n.organiserGoLiveNeedsRole,
                offerRoles: !minor,
              ),
            ),
          ),
      if (photos)
        ChoiceCard(
          icon: AppIcons.imageAdd,
          title: l10n.storyModeStory,
          subtitle: l10n.miscShareStoryDetail,
          onTap: () => go(const StoryCreatorRoute()),
        ),
      if (designer && ref.capabilityAllows(Capability.reels))
        ChoiceCard(
          icon: AppIcons.reels,
          title: l10n.storyModeReel,
          subtitle: l10n.miscShareReelDetail,
          onTap: () => go(const ReelRecordRoute()),
        ),
    ];
    return <Widget>[
      for (final row in rows) ...<Widget>[
        const SizedBox(height: AppSpaceTokens.s12),
        row,
      ],
    ];
  }
}
