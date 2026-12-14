import 'dart:async';

import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/features/profile/presentation/body_settings_screen.dart';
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
  body,
  parentApproval,
  help,
  blockedAccounts;

  Widget get screen => switch (this) {
    SettingsPage.editProfile => const EditProfileScreen(),
    SettingsPage.accountData => const AccountDataScreen(),
    SettingsPage.notifications => const NotificationSettingsScreen(),
    SettingsPage.privacy => const PrivacySettingsScreen(),
    SettingsPage.appearance => const AppearanceScreen(),
    SettingsPage.body => const BodySettingsScreen(),
    SettingsPage.parentApproval => const ParentConsentScreen(),
    SettingsPage.help => const HelpSupportScreen(),
    SettingsPage.blockedAccounts => const BlockedAccountsScreen(),
  };
}

/// The page open beside the Settings list. Null shows Account and Data, the
/// page the iPad frame opens on.
final NotifierProvider<SelectedSettingsPage, SettingsPage?>
selectedSettingsPageProvider =
    NotifierProvider<SelectedSettingsPage, SettingsPage?>(
      SelectedSettingsPage.new,
    );

/// The keys that keep a Settings page's state while it moves between the
/// split's detail pane and the narrowed page of one route. One set per
/// Settings route, not per app: a Settings route pushed over Settings (the
/// Vault's "Download my data" opens /settings/account over /settings) builds
/// a second split, and a key the two shared threw a duplicate-key assertion
/// there. A Scaffold that tree breaks off stays registered with its
/// messenger until disposed, the likely cause of the page's toast throwing
/// "Looking up a deactivated widget's ancestor" (N223).
class SettingsPageKeyScope extends StatefulWidget {
  const SettingsPageKeyScope({required this.child, super.key});

  final Widget child;

  /// The key for [page] in the nearest scope; none outside one.
  static GlobalKey? keyOf(BuildContext context, SettingsPage page) => context
      .dependOnInheritedWidgetOfExactType<_SettingsPageKeys>()
      ?.keys[page];

  @override
  State<SettingsPageKeyScope> createState() => _SettingsPageKeyScopeState();
}

class _SettingsPageKeyScopeState extends State<SettingsPageKeyScope> {
  final Map<SettingsPage, GlobalKey> _keys = <SettingsPage, GlobalKey>{
    for (final page in SettingsPage.values)
      page: GlobalKey(debugLabel: 'settings ${page.name}'),
  };

  @override
  Widget build(BuildContext context) =>
      _SettingsPageKeys(keys: _keys, child: widget.child);
}

class _SettingsPageKeys extends InheritedWidget {
  const _SettingsPageKeys({required this.keys, required super.child});

  final Map<SettingsPage, GlobalKey> keys;

  @override
  bool updateShouldNotify(_SettingsPageKeys oldWidget) =>
      keys != oldWidget.keys;
}

class SelectedSettingsPage extends Notifier<SettingsPage?> {
  @override
  SettingsPage? build() => null;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void select(SettingsPage? page) => state = page;
}

/// Settings on an expanded window (landscape, and the 12.9 inch iPad in
/// portrait): the list at 389 beside the chosen page with no line between
/// (the Figma landscape frame). A medium window (the iPad mini and Air in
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
        onBack: () => ref
            .read(selectedSettingsPageProvider.notifier)
            .select(SettingsPage.accountData),
        child: KeyedSubtree(
          key: SettingsPageKeyScope.keyOf(context, page),
          child: page.screen,
        ),
      ),
    );
  }
}

/// Opens [page] from a row of a Settings page: in the panes of an expanded
/// window it takes the detail pane, as the list's own rows do; elsewhere it
/// is [route], pushed. A pushed route there would stack a second split over
/// the first, both showing the one page.
void openSettingsPage(
  BuildContext context,
  WidgetRef ref,
  SettingsPage page,
  GoRouteData route,
) {
  if (context.windowClass.isExpanded) {
    ref.read(selectedSettingsPageProvider.notifier).select(page);
  } else {
    unawaited(route.push<void>(context));
  }
}

/// A Settings route: the page itself on a phone, inset on the region's
/// margins on a medium window, and the panes with that page open on an
/// expanded one.
class SettingsEntry extends StatelessWidget {
  const SettingsEntry({required this.page, super.key});

  final SettingsPage page;

  @override
  Widget build(BuildContext context) => SettingsPageKeyScope(
    child: context.windowClass.isExpanded
        ? SettingsSplit(openPage: page)
        : YouInset(child: page.screen),
  );
}
