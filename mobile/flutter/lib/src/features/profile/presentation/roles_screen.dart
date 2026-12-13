import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Account Roles: switch the Event Organiser and Model roles on or off. The
/// organiser role is for accounts aged 18 and over; a minor sees the reason
/// in place of the switch.
class RolesScreen extends ConsumerWidget {
  const RolesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final roles = ref.watch(myRolesProvider);
    final viewer = ref.watch(signedInViewerProvider).value;
    final adult = viewer?.isAdult ?? false;
    return AppScreen(
      surface: true,
      heading: l10n.rolesTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (PaneBack.close(context)) return;
        if (context.canPop()) {
          context.pop();
        } else {
          const SettingsRoute().go(context);
        }
      },
      body: switch (roles) {
        AsyncValue(:final value?) => _RolesBody(
          roles: value,
          adult: adult,
          designer: viewer?.isDesigner ?? false,
          me: viewer?.username,
        ),
        AsyncError() => Center(
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.rolesLoadFailedTitle,
            body: l10n.settingsLoadFailedBody,
            actionLabel: l10n.settingsLoadFailedRetry,
            onAction: () => ref.invalidate(myRolesProvider),
          ),
        ),
        _ => AppFlatListSkeleton(items: _loadingItems()),
      },
    );
  }
}

class _RolesBody extends ConsumerWidget {
  const _RolesBody({
    required this.roles,
    required this.adult,
    required this.designer,
    required this.me,
  });

  final Set<String> roles;
  final bool adult;
  final bool designer;
  final String? me;

  Future<void> _switch(
    BuildContext context,
    WidgetRef ref,
    String role, {
    required bool on,
  }) async {
    final l10n = context.l10n;
    final notifier = ref.read(myRolesProvider.notifier);
    await runAction(
      context,
      () => on ? notifier.enable(role) : notifier.disable(role),
      failureText: l10n.rolesToggleFailed,
    );
    if (role == organiserRole || role == modelRole) {
      ref.invalidate(signedInViewerProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final organiser = roles.contains(organiserRole);
    final model = roles.contains(modelRole);
    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppLayoutTokens.pageMargin,
            AppSpaceTokens.s8,
            AppLayoutTokens.pageMargin,
            AppLayoutTokens.itemGap,
          ),
          child: Text(
            l10n.rolesIntro,
            style: context.appType.body.copyWith(
              color: context.appColors.textSecondary,
            ),
          ),
        ),
        if (adult || organiser)
          AppFlatRow.toggle(
            icon: AppIcons.calendar,
            title: l10n.rolesOrganiserTitle,
            detail: l10n.rolesOrganiserMeta,
            value: organiser,
            onChanged: (on) =>
                unawaited(_switch(context, ref, organiserRole, on: on)),
          )
        else
          AppFlatRow(
            icon: AppIcons.calendar,
            title: l10n.rolesOrganiserTitle,
            detail: l10n.rolesOrganiserMinor,
            chevron: false,
          ),
        AppFlatRow.toggle(
          icon: AppIcons.user,
          title: l10n.rolesModelTitle,
          detail: l10n.rolesModelMeta,
          value: model,
          onChanged: (on) =>
              unawaited(_switch(context, ref, modelRole, on: on)),
        ),
        if (model || organiser)
          AppFlatRow(
            icon: AppIcons.calendar,
            title: l10n.bookingInboxTitle,
            onPressed: () =>
                unawaited(const BookingsRoute().push<void>(context)),
          ),
        if (model)
          AppFlatRow(
            icon: AppIcons.edit,
            title: l10n.rolesEditModel,
            onPressed: () =>
                unawaited(const ModelEditRoute().push<void>(context)),
          ),
        if (ref.capabilityOn(Capability.pressBuyers)) ...<Widget>[
          if (adult || roles.contains(pressRole))
            AppFlatRow(
              icon: AppIcons.megaphone,
              title: l10n.rolesPressTitle,
              detail: roles.contains(pressRole)
                  ? l10n.rolesPressOn
                  : l10n.rolesPressMeta,
              onPressed: () =>
                  unawaited(const PressRoute().push<void>(context)),
            )
          else
            AppFlatRow(
              icon: AppIcons.megaphone,
              title: l10n.rolesPressTitle,
              detail: l10n.rolesAdultOnly,
              chevron: false,
            ),
          if (adult || roles.contains(buyerRole))
            AppFlatRow(
              icon: AppIcons.bag,
              title: l10n.rolesBuyerTitle,
              detail: roles.contains(buyerRole)
                  ? l10n.rolesBuyerOn
                  : l10n.rolesBuyerMeta,
              onPressed: () =>
                  unawaited(const BuyerRoute().push<void>(context)),
            )
          else
            AppFlatRow(
              icon: AppIcons.bag,
              title: l10n.rolesBuyerTitle,
              detail: l10n.rolesAdultOnly,
              chevron: false,
            ),
          if (roles.contains(buyerRole) || designer)
            AppFlatRow(
              icon: AppIcons.messages,
              title: l10n.inquiriesTitle,
              detail: l10n.inquiriesRowMeta,
              onPressed: () =>
                  unawaited(const InquiriesRoute().push<void>(context)),
            ),
          if (roles.contains(buyerRole) || designer)
            AppFlatRow(
              icon: AppIcons.receipt,
              title: l10n.wholesaleOrdersTitle,
              detail: l10n.wholesaleOrdersMeta,
              onPressed: () =>
                  unawaited(const WholesaleOrdersRoute().push<void>(context)),
            ),
          if (designer)
            AppFlatRow(
              icon: AppIcons.tag,
              title: l10n.wholesaleSettingsTitle,
              detail: l10n.wholesaleSettingsMeta,
              onPressed: () =>
                  unawaited(const WholesaleSettingsRoute().push<void>(context)),
            ),
          if (designer)
            AppFlatRow(
              icon: AppIcons.image,
              title: l10n.pressKitTitle,
              detail: l10n.pressKitSettingsMeta,
              onPressed: () => unawaited(
                DesignerPressKitRoute(username: me ?? '').push<void>(context),
              ),
            ),
        ],
      ],
    );
  }
}

/// Whether [error] is the API refusing the organiser role for a minor.
bool isOrganiserAgeRefusal(Object error) =>
    error is NoAccessError && error.reason == 'age_band';

/// The loading drawing of the page: its heads and rows, as loaded.
List<AppFlatSkeletonItem> _loadingItems() => <AppFlatSkeletonItem>[
  AppFlatSkeletonItem.note(
    body: true,
    top: AppSpaceTokens.s8,
  ),
  AppFlatSkeletonItem.row(detail: true, end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.row(detail: true, end: AppFlatSkeletonEnd.toggle),
  AppFlatSkeletonItem.row(detail: true),
  AppFlatSkeletonItem.row(detail: true),
];
