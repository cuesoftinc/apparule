import 'dart:async';

import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/help_support_screen.dart';
import 'package:apparule/src/features/profile/presentation/notification_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings pages that open in the detail pane of an expanded window.
enum SettingsPage {
  editProfile,
  accountData,
  notifications,
  privacy,
  appearance,
  help;

  Widget get screen => switch (this) {
    SettingsPage.editProfile => const EditProfileScreen(),
    SettingsPage.accountData => const AccountDataScreen(),
    SettingsPage.notifications => const NotificationSettingsScreen(),
    SettingsPage.privacy => const PrivacySettingsScreen(),
    SettingsPage.appearance => const AppearanceScreen(),
    SettingsPage.help => const HelpSupportScreen(),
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

/// Settings on a medium or expanded window: the list beside the chosen page
/// with no line between (the Figma landscape frame), in portrait as in
/// landscape (C84): the list is 389 on an expanded window and 44% of the
/// panes (280 to 340) on a medium one, as iPadOS Settings keeps its sidebar
/// in portrait.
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
      primaryWidth: settingsListWidth,
      primary: const SettingsScreen(inPanes: true),
      secondary: PaneBack(
        onBack: () => ref
            .read(selectedSettingsPageProvider.notifier)
            .select(SettingsPage.accountData),
        child: KeyedSubtree(
          key: ValueKey<SettingsPage>(page),
          child: page.screen,
        ),
      ),
    );
  }
}

/// The Settings list's width in panes [width] wide.
double settingsListWidth(double width) =>
    width >= 800 ? 389 : (width * 0.44).clamp(280.0, 340.0).roundToDouble();

/// A Settings route: the page itself on a phone, the panes with that page
/// open on a medium or expanded window.
class SettingsEntry extends StatelessWidget {
  const SettingsEntry({required this.page, super.key});

  final SettingsPage page;

  @override
  Widget build(BuildContext context) => context.windowClass.isCompact
      ? page.screen
      : SettingsSplit(openPage: page);
}
