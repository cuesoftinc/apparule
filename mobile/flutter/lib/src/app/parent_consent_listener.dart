import 'package:apparule/src/core/data/parent_consent_refusals.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// A held account (13 to 17, no parent's approval yet) reaches only its
/// Parent Approval screen. When the API refuses a call for it
/// (`parent_consent_pending`, an approval the app had not read yet), the
/// approval is read again, and the router moves the account to that screen.
class ParentConsentListener extends ConsumerWidget {
  const ParentConsentListener({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<int>(parentConsentRefusalsProvider, (_, _) {
      ref.invalidate(parentConsentStatusProvider);
    });
    return child;
  }
}
