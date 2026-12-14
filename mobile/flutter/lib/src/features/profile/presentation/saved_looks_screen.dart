import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The looks the signed-in account saved, opened from the Saved shortcut on
/// You; the Looks tab itself lists only the account's own looks.
class SavedLooksScreen extends ConsumerWidget {
  const SavedLooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final username = ref
        .watch(profileViewModelProvider)
        .value
        ?.profile
        .username;
    final key = (username: username ?? '', tab: ProfileTab.saved);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppHeader(
              title: l10n.youShortcutSaved,
              backLabel: l10n.signInBack,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: username == null
                  ? const CustomScrollView(
                      physics: NeverScrollableScrollPhysics(),
                      slivers: <Widget>[ProfileTilesSkeleton()],
                    )
                  : AppRefreshScrollView(
                      screenInsets: false,
                      onRefresh: () => ref
                          .read(profileTilesProvider(key).notifier)
                          .refresh(),
                      onNearEnd: profileTabNearEnd(
                        ref,
                        username,
                        ProfileTab.saved,
                      ),
                      slivers: <Widget>[
                        ProfileTabSliver(
                          username: username,
                          tab: ProfileTab.saved,
                          own: true,
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [SavedLooksScreen] over the current screen, on the root navigator:
/// above the tab shell, with no tab bar.
Future<void> showSavedLooks(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(builder: (_) => const SavedLooksScreen()),
    );
