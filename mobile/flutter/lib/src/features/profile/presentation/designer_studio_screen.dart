import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The Designer Studio (R15), a page of the You tab for designers: what a
/// designer makes (looks, Reels, Go Live) and runs (earnings, shows and
/// events), each row an existing screen. A shopper is offered Become a
/// Designer instead.
class DesignerStudioScreen extends ConsumerWidget {
  const DesignerStudioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final viewer = ref.watch(signedInViewerProvider).value;
    final designer = viewer?.isDesigner ?? false;
    final photos = ref.capabilityAllows(Capability.uploadsImages);
    final reels = ref.capabilityAllows(Capability.reels);
    final live =
        ref.capabilityAllows(Capability.live) && (viewer?.canHostLive ?? false);
    void open(GoRouteData route) => unawaited(route.push<void>(context));
    final page = AppScreen(
      surface: true,
      heading: l10n.studioTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const ProfileRoute().go(context);
        }
      },
      body: Builder(
        builder: (context) => ListView(
          padding: appScrollPadding(context, EdgeInsets.zero),
          children: <Widget>[
            if (!designer)
              AppFlatRow(
                icon: AppIcons.sparkles,
                title: l10n.settingsBecomeDesigner,
                detail: l10n.studioNotDesignerBody,
                onPressed: () => open(const DesignerOnboardingRoute()),
              )
            else ...<Widget>[
              AppSectionHead(l10n.studioToolsSection),
              if (photos)
                AppFlatRow(
                  icon: AppIcons.tryOn,
                  title: l10n.studioPostLook,
                  detail: l10n.studioPostLookMeta,
                  onPressed: () => open(const ComposerRoute()),
                ),
              if (reels)
                AppFlatRow(
                  icon: AppIcons.reels,
                  title: l10n.studioPostReel,
                  detail: l10n.studioPostReelMeta,
                  onPressed: () => open(const ReelRecordRoute()),
                ),
              if (live)
                AppFlatRow(
                  icon: AppIcons.radio,
                  title: l10n.studioGoLive,
                  detail: l10n.studioGoLiveMeta,
                  onPressed: () => open(const GoLiveRoute()),
                ),
              AppSectionHead(l10n.studioBusinessSection, spaced: true),
              AppFlatRow(
                icon: AppIcons.users,
                title: l10n.clientBookTitle,
                detail: l10n.clientBookMeta,
                onPressed: () => open(const ClientBookRoute()),
              ),
              AppFlatRow(
                icon: AppIcons.wallet,
                title: l10n.earningsTitle,
                detail: l10n.studioEarningsMeta,
                onPressed: () => open(const EarningsRoute()),
              ),
              AppFlatRow(
                icon: AppIcons.calendar,
                title: l10n.studioShows,
                detail: l10n.studioShowsMeta,
                onPressed: () => open(const RunwaysRoute()),
              ),
            ],
          ],
        ),
      ),
    );
    return context.windowClass.isCompact
        ? page
        : ColoredBox(
            color: context.appColors.bgSurface,
            child: YouInset(child: page),
          );
  }
}
