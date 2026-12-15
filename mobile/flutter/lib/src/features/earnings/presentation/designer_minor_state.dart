import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the signed-in account is under 18 (no `18_plus` band, which the
/// API reads as 13 to 17 too). Designers and payout accounts are 18 and over,
/// as Live and Ads are; an account that has not loaded yet is not held, and
/// the API refuses it with `403 age_band` all the same.
bool isUnderEighteen(WidgetRef ref) =>
    !(ref.watch(signedInViewerProvider).value?.isAdult ?? true);

/// A screen of the designer role or of payouts, for an account under 18: the
/// reason and no button, so there is nothing to tap that cannot work.
class DesignerMinorScreen extends StatelessWidget {
  const DesignerMinorScreen({
    required this.heading,
    required this.onBack,
    super.key,
  });

  final String heading;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppScreen(
      heading: heading,
      onBack: onBack,
      backLabel: l10n.screenBackLabel,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.lock,
            title: l10n.designerMinorTitle,
            body: l10n.designerMinorBody,
          ),
        ),
      ),
    );
  }
}
