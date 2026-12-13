import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/choice_card.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart'
    show myRolesProvider;
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The ➕ tab's unified create chooser (M-11, canvas 548:2725): a
/// two-option Sheet on the C1b choice-card language — "Take measurements"
/// (primary, accent border) hands off to the capture entry gesture
/// (guide on first run, camera once the persisted flag is set), "Post an
/// outfit" is designer-gated: designers see the fit-data subtitle and
/// route to the C15 composer; non-designers route to C13
/// become-a-designer ("Become a designer to post").
///
/// On a wide window a trigger's [anchor] opens it as a popover beside that
/// control, not a card centred over the page.
Future<void> showCreateChooser(BuildContext context, {BuildContext? anchor}) {
  // A role switched on elsewhere (the web) shows here without a restart.
  ProviderScope.containerOf(context).invalidate(myRolesProvider);
  if (anchor != null && !context.windowClass.isCompact) {
    return Sheet.showAnchored<void>(
      context,
      anchor: anchor,
      title: context.l10n.createChooserTitle,
      width: 400,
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

    final access = ref.watch(hostAccessProvider);
    final minor = access != null && !access.adult;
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
          // A look is offered only where the deployment takes photos.
          if (ref.capabilityAllows(Capability.uploadsImages)) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            ChoiceCard(
              icon: AppIcons.shirt,
              title: l10n.createChooserPostTitle,
              subtitle: designer
                  ? l10n.createChooserPostMetaDesigner
                  : l10n.createChooserPostMetaNonDesigner,
              // Designer-gated (M-11): designers compose (C15), everyone
              // else lands on become-a-designer (C13).
              onTap: () => _open(
                context,
                designer
                    ? const ComposerRoute().push<void>
                    : const DesignerOnboardingRoute().push<void>,
              ),
            ),
          ],
          if (access != null && access.events) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            ChoiceCard(
              icon: AppIcons.calendarPlus,
              title: l10n.organiserHostEventTitle,
              subtitle: l10n.organiserHostEventMeta,
              onTap: () => _open(context, const MyEventsRoute().push<void>),
            ),
          ],
          // Go Live: open for designers and organisers aged 18 and over; the
          // rest read why it is closed.
          if (ref.capabilityAllows(Capability.live)) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            if (access != null && access.live)
              ChoiceCard(
                icon: AppIcons.radio,
                title: l10n.organiserGoLiveTitle,
                subtitle: l10n.organiserGoLiveMeta,
                onTap: () => _open(context, const GoLiveRoute().push<void>),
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
                  // A closed row still answers a tap: it says why, and
                  // offers the roles when a role would open it.
                  onTap: () => _explain(
                    context,
                    minor
                        ? l10n.organiserGoLiveMinor
                        : l10n.organiserGoLiveNeedsRole,
                    offerRoles: !minor,
                  ),
                ),
              ),
          ],
          if (ref.capabilityAllows(Capability.uploadsImages)) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            ChoiceCard(
              icon: AppIcons.imageAdd,
              title: l10n.storyModeStory,
              subtitle: l10n.miscShareStoryDetail,
              onTap: () => _open(context, const StoryCreatorRoute().push<void>),
            ),
          ],
          if (designer && ref.capabilityAllows(Capability.reels)) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            ChoiceCard(
              icon: AppIcons.reels,
              title: l10n.storyModeReel,
              subtitle: l10n.miscShareReelDetail,
              onTap: () => _open(context, const ReelRecordRoute().push<void>),
            ),
          ],
        ],
      ),
    );
  }
}
