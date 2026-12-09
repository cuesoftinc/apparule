import 'dart:async';

import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/help_support_screen.dart';
import 'package:apparule/src/features/profile/presentation/notification_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/features/safety/presentation/blocked_accounts_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings pages that open in the detail pane of an expanded window.
enum SettingsPage {
  editProfile,
  accountData,
  notifications,
  privacy,
  appearance,
  parentApproval,
  help,
  blockedAccounts,
  designerOnboarding,
  payoutAccount,
  earnings;

  /// Pages that draw their own inset on a medium window, so that route
  /// shows the page alone.
  bool get insetsItself => switch (this) {
    SettingsPage.designerOnboarding ||
    SettingsPage.payoutAccount ||
    SettingsPage.earnings => true,
    _ => false,
  };

  /// The page whose Back leads out of this one inside the panes.
  SettingsPage get parent => switch (this) {
    SettingsPage.blockedAccounts => SettingsPage.privacy,
    SettingsPage.payoutAccount => SettingsPage.earnings,
    _ => SettingsPage.accountData,
  };

  Widget get screen => switch (this) {
    SettingsPage.editProfile => const EditProfileScreen(),
    SettingsPage.accountData => const AccountDataScreen(),
    SettingsPage.notifications => const NotificationSettingsScreen(),
    SettingsPage.privacy => const PrivacySettingsScreen(),
    SettingsPage.appearance => const AppearanceScreen(),
    SettingsPage.parentApproval => const ParentConsentScreen(),
    SettingsPage.help => const HelpSupportScreen(),
    SettingsPage.blockedAccounts => const BlockedAccountsScreen(),
    SettingsPage.designerOnboarding => const DesignerOnboardingScreen(),
    SettingsPage.payoutAccount => const PayoutAccountScreen(),
    SettingsPage.earnings => const EarningsScreen(),
  };
}

/// The page open beside the Settings list. Null shows Account and Data, the
/// page the iPad frame opens on.
final NotifierProvider<SelectedSettingsPage, SettingsPage?>
selectedSettingsPageProvider =
    NotifierProvider<SelectedSettingsPage, SettingsPage?>(
      SelectedSettingsPage.new,
    );

class SelectedSettingsPage extends Notifier<SettingsPage?> {
  @override
  SettingsPage? build() => null;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void select(SettingsPage? page) => state = page;
}

/// Settings on an expanded window (landscape, and the 12.9 inch iPad in
/// portrait): the list at 389 beside the chosen page with no line between
/// (the Figma landscape frame draws none). A medium window (the iPad mini and Air in
/// portrait) has no room for two readable panes beside the rail, so each
/// page fills the region alone (C84).
class SettingsSplit extends ConsumerStatefulWidget {
  const SettingsSplit({this.openPage, super.key});

  /// A page opened by its own route (a saved link to Appearance).
  final SettingsPage? openPage;

  @override
  ConsumerState<SettingsSplit> createState() => _SettingsSplitState();
}

class _SettingsSplitState extends ConsumerState<SettingsSplit> {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(SettingsSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openPage != widget.openPage) _open();
  }

  void _open() {
    final page = widget.openPage;
    if (page == null) return;
    unawaited(
      Future<void>.microtask(() {
        if (mounted) {
          ref.read(selectedSettingsPageProvider.notifier).select(page);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final page =
        ref.watch(selectedSettingsPageProvider) ?? SettingsPage.accountData;
    return SplitPanes(
      divider: false,
      primaryWidth: (width) => 389,
      primary: const SettingsScreen(inPanes: true),
      secondary: PaneBack(
        onBack: () =>
            ref.read(selectedSettingsPageProvider.notifier).select(page.parent),
        child: KeyedSubtree(
          key: ValueKey<SettingsPage>(page),
          child: page.screen,
        ),
      ),
    );
  }
}

/// A Settings route: the page itself on a phone, inset on the region's
/// margins on a medium window, and the panes with that page open on an
/// expanded one.
class SettingsEntry extends StatelessWidget {
  const SettingsEntry({required this.page, super.key});

  final SettingsPage page;

  @override
  Widget build(BuildContext context) => context.windowClass.isExpanded
      ? SettingsSplit(openPage: page)
      : page.insetsItself
      ? page.screen
      : YouInset(child: page.screen);
}

/// Opens [page] from inside a Settings page: in the detail pane when
/// [context] sits in one (the list keeps its selection, Back stays in the
/// panes), else by [route] (pushed, or replacing the page when [replace]).
void openSettingsPage(
  BuildContext context,
  WidgetRef ref,
  SettingsPage page,
  GoRouteData route, {
  bool replace = false,
}) {
  if (PaneBack.inPane(context)) {
    ref.read(selectedSettingsPageProvider.notifier).select(page);
    return;
  }
  if (replace) {
    route.pushReplacement(context);
  } else {
    unawaited(route.push<void>(context));
  }
}
