import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// B7 sub-screen — Help and Support: the measurement guide, the support
/// page and the two canonical legal pages as flat rows. The Figma Settings
/// frame draws the row and no page, so it takes the Settings row style.
class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    Future<bool> open(String url) =>
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

    return AppScreen(
      surface: true,
      heading: l10n.helpTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (PaneBack.close(context)) return;
        if (context.canPop()) {
          context.pop();
        } else {
          const SettingsRoute().go(context);
        }
      },
      body: Builder(
        builder: (context) => ListView(
          padding: appScrollPadding(context, EdgeInsets.zero),
          children: <Widget>[
            AppSectionHead(l10n.helpGuideSection),
            AppFlatRow(
              icon: AppIcons.ruler,
              title: l10n.helpGuideRow,
              detail: l10n.helpGuideRowMeta,
              onPressed: () => const CaptureGuideRoute().push<void>(context),
            ),
            AppSectionHead(l10n.helpSupportSection, spaced: true),
            AppFlatRow(
              icon: AppIcons.mail,
              title: l10n.helpContactRow,
              detail: l10n.helpContactRowMeta,
              onPressed: () => open(kSupportUrl),
            ),
            AppSectionHead(l10n.helpLegalSection, spaced: true),
            AppFlatRow(
              icon: AppIcons.link,
              title: l10n.helpTermsRow,
              onPressed: () => open(kTermsUrl),
            ),
            AppFlatRow(
              icon: AppIcons.lock,
              title: l10n.helpPrivacyRow,
              onPressed: () => open(kPrivacyUrl),
            ),
          ],
        ),
      ),
    );
  }
}
