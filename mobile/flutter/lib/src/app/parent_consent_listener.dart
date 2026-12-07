import 'package:apparule/src/core/data/parent_consent_refusals.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Says why a post, message, measurement or order did not go through for a
/// 13 to 17 account whose parent or guardian has not approved it yet: every
/// such refusal from the API (`parent_consent_pending`) toasts the reason
/// with a way to Settings, wherever in the app it was tried.
class ParentConsentListener extends ConsumerWidget {
  const ParentConsentListener({
    required this.router,
    required this.child,
    super.key,
  });

  final GoRouter router;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<int>(parentConsentRefusalsProvider, (_, _) {
      ref.invalidate(parentConsentStatusProvider);
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      final l10n = context.l10n;
      showAppToastOn(
        messenger,
        l10n.parentConsentHeld,
        actionLabel: l10n.parentConsentHeldAction,
        onAction: () => router.go(const SettingsRoute().location),
      );
    });
    return child;
  }
}
