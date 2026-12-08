import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/state_area.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// A post going up on a medium or expanded window (C84): the picture or clip
/// being posted fills the media side of the window, and the progress card,
/// its note and the action stand beside it in landscape or under it in
/// portrait, on the phone's Ground. Never the phone screen in a column.
class AdaptivePostingPage extends StatelessWidget {
  const AdaptivePostingPage({
    required this.title,
    required this.backLabel,
    required this.onBack,
    required this.media,
    required this.card,
    required this.note,
    required this.action,
    super.key,
  });

  final String title;
  final String backLabel;
  final VoidCallback onBack;

  /// The picture or clip being posted, laid out to fill its box.
  final Widget media;

  /// The processing card that follows the upload.
  final Widget card;

  /// The line under the card.
  final Widget note;

  /// Done, or Try Again once the post failed.
  final Widget action;

  /// The header's own side inset, which the top row lets overflow so the
  /// back button lines up with the page margin.
  static double headerInset(BuildContext context) =>
      AppPlatform.resolve(context).isIos ? AppSpaceTokens.s20 : 12;

  /// The page's header across the top row.
  static Widget topRow(
    BuildContext context, {
    required String title,
    required String backLabel,
    required VoidCallback onBack,
  }) {
    final inset = headerInset(context);
    return LayoutBuilder(
      builder: (context, box) => OverflowBox(
        maxWidth: box.maxWidth + 2 * inset,
        minWidth: box.maxWidth + 2 * inset,
        child: AppHeader(title: title, onBack: onBack, backLabel: backLabel),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AdaptiveMediaPage(
    ground: context.appColors.bgGround,
    topRow: topRow(context, title: title, backLabel: backLabel, onBack: onBack),
    mediaBuilder: (context, _) => media,
    copyBuilder: (context, _) => Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[card, note],
      ),
    ),
    actions: action,
  );
}

/// A posting screen's state that ends the post (no access, a limit) on a
/// medium or expanded window: the header across the top and the state
/// centred in all the room under it, on the phone's Ground.
class AdaptivePostingState extends StatelessWidget {
  const AdaptivePostingState({
    required this.title,
    required this.backLabel,
    required this.onBack,
    required this.child,
    super.key,
  });

  final String title;
  final String backLabel;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.appColors.bgGround,
    body: SafeArea(
      bottom: false,
      child: AdaptiveStateArea(
        header: AppHeader(title: title, onBack: onBack, backLabel: backLabel),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: child,
        ),
      ),
    ),
  );
}
