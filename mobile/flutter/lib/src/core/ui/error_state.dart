import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Error State` Kind axis (284:2092).
enum ErrorStateKind { generic, offline }

/// ErrorState — the Figma `Error State` set (284:2092): one plain sentence
/// and one Retry. Offline says there is no connection; Generic names what
/// could not load. Error copy is plain words, never a code.
class ErrorState extends StatelessWidget {
  const ErrorState({
    required this.message,
    required this.onRetry,
    this.kind = ErrorStateKind.generic,
    this.retryLabel,
    super.key,
  });

  final String message;
  final VoidCallback? onRetry;
  final ErrorStateKind kind;
  final String? retryLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              kind == ErrorStateKind.offline
                  ? AppIcons.wifiOff
                  : AppIcons.alert,
              size: AppIconTokens.xl,
              color: colors.textSecondary,
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: context.appType.body.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AppSpaceTokens.s16),
            Button(
              label: retryLabel ?? context.l10n.screenRetry,
              onPressed: onRetry,
              kind: ButtonKind.secondary,
            ),
          ],
        ),
      ),
    );
  }
}
