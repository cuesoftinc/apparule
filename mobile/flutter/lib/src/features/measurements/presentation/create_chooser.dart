import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/choice_card.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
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
Future<void> showCreateChooser(BuildContext context) {
  return Sheet.show<void>(
    context,
    title: context.l10n.createChooserTitle,
    bodyPadding: EdgeInsets.zero,
    child: const _CreateChooserBody(),
  );
}

class _CreateChooserBody extends ConsumerWidget {
  const _CreateChooserBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The designer state flips the Post-an-outfit subtitle (M-11), read
    // from the signed-in account.
    final designer =
        ref.watch(signedInViewerProvider).value?.isDesigner ?? false;

    final access = ref.watch(hostAccessProvider);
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
            primary: true,
            onTap: () {
              Navigator.of(context).pop();
              // The guide-first-run branch lives in the shared launcher.
              unawaited(launchCaptureFlow(context, ref));
            },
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
              onTap: () {
                Navigator.of(context).pop();
                // Designer-gated (M-11): designers compose (C15),
                // everyone else lands on become-a-designer (C13).
                unawaited(
                  designer
                      ? const ComposerRoute().push<void>(context)
                      : const DesignerOnboardingRoute().push<void>(context),
                );
              },
            ),
          ],
          if (access != null && access.events) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            ChoiceCard(
              icon: AppIcons.calendarPlus,
              title: l10n.organiserHostEventTitle,
              subtitle: l10n.organiserHostEventMeta,
              onTap: () {
                Navigator.of(context).pop();
                unawaited(const MyEventsRoute().push<void>(context));
              },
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
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(const GoLiveRoute().push<void>(context));
                },
              )
            else
              Opacity(
                opacity: 0.6,
                child: ChoiceCard(
                  icon: AppIcons.radio,
                  title: l10n.organiserGoLiveTitle,
                  subtitle: access != null && !access.adult
                      ? l10n.organiserGoLiveMinor
                      : l10n.organiserGoLiveNeedsRole,
                ),
              ),
          ],
          const SizedBox(height: AppSpaceTokens.s12),
          ChoiceCard(
            icon: AppIcons.radio,
            title: l10n.createChooserMoreTitle,
            subtitle: l10n.createChooserMoreMeta,
            onTap: () {
              Navigator.of(context).pop();
              unawaited(showCreateMenu(context));
            },
          ),
        ],
      ),
    );
  }
}
