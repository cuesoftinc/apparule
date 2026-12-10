import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// ComingSoonScreen — the placeholder a pre-declared route builds until the
/// owning area fills its screen file. It draws the area's title inside the
/// shared screen recipe and offers Back when the route can pop; it is never
/// shown once the area merges.
class ComingSoonScreen extends StatelessWidget {
  const ComingSoonScreen({
    required this.title,
    this.showHeader = true,
    super.key,
  });

  final String title;

  /// Tab destinations sit under the shell and draw no back button.
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final body = Center(
      child: Text(
        title,
        textAlign: TextAlign.center,
        style: context.appType.heading.copyWith(
          color: context.appColors.textSecondary,
        ),
      ),
    );
    return AppScreen(
      title: showHeader ? title : null,
      onBack: showHeader && context.canPop() ? context.pop : null,
      backLabel: context.l10n.screenBackLabel,
      body: body,
    );
  }
}
