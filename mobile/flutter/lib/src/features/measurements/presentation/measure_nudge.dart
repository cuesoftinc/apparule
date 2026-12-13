import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// R7: the quiet card on the Home feed for someone with no measurements. It
/// shows only once the vault has loaded empty, opens the capture flow and can
/// be dismissed for the session.
class MeasureNudge extends ConsumerWidget {
  const MeasureNudge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(vaultViewModelProvider).value;
    if (sessions == null || sessions.isNotEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppLayoutTokens.pageMargin,
        vertical: AppSpaceTokens.s8,
      ),
      child: AppBanner(
        message: l10n.measureNudgeMessage,
        dismissable: true,
        actionLabel: l10n.measureNudgeAction,
        onAction: () => unawaited(launchCaptureFlow(context, ref)),
      ),
    );
  }
}
