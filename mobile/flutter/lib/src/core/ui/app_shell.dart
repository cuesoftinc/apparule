import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The persistent five-tab shell — Feed · Discover · Try On · Orders ·
/// Profile (Figma `Tab Bar`) — hosting the StatefulShellRoute's branch
/// navigators over [AppTabBar].
class AppShell extends StatelessWidget {
  const AppShell({
    required this.navigationShell,
    required this.onCreate,
    this.ordersBadge,
    super.key,
  });

  /// Branch order ↔ tab mapping: Try On is an entry GESTURE with no branch
  /// behind it, so the four shell branches skip [AppTab.tryOn] while the
  /// bar keeps its five slots.
  static const List<AppTab> _branchTabs = <AppTab>[
    AppTab.feed,
    AppTab.discover,
    AppTab.orders,
    AppTab.profile,
  ];

  final StatefulNavigationShell navigationShell;

  /// Try On tab gesture (the customer branch pushes the full-screen capture
  /// flow over the shell; the designer composer arrives with its own frames).
  final VoidCallback onCreate;

  /// MI-16 Orders-tab badge count (pass-through to the AppTabBar axis).
  final int? ordersBadge;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: AppTabBar(
        active: _branchTabs[navigationShell.currentIndex],
        ordersBadge: ordersBadge,
        onSelect: (tab) {
          if (tab == AppTab.tryOn) {
            onCreate();
            return;
          }
          final branch = _branchTabs.indexOf(tab);
          navigationShell.goBranch(
            branch,
            // Re-tapping the active tab pops that branch back to its root
            // — the fix for the legacy back-at-root re-push chains (CV-7).
            initialLocation: branch == navigationShell.currentIndex,
          );
        },
      ),
    );
  }
}
