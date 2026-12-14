import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The stages the Figma `Processing Card` draws (277:1232): Uploading,
/// Checking (then Processing and Ready in the flow) and Failed.
enum ProcessingStage { uploading, checking, processing, ready, failed }

/// ProcessingCard — the Figma `Processing Card` (277:1232): a media
/// thumbnail, the stage line and a progress track, or Failed with Retry.
/// [progress] is 0 to 1 while uploading; the other busy stages show an
/// indeterminate track.
class ProcessingCard extends StatelessWidget {
  const ProcessingCard({
    required this.stage,
    required this.title,
    required this.image,
    this.progress,
    this.detail,
    this.retryLabel,
    this.onRetry,
    this.onCancel,
    this.cancelLabel,
    super.key,
  });

  final ProcessingStage stage;
  final String title;
  final String? detail;
  final ImageProvider<Object>? image;
  final double? progress;
  final String? retryLabel;

  /// Retry on a failed card; null draws none (a failure that sending the
  /// same file again cannot mend).
  final VoidCallback? onRetry;

  /// A close control at the right while a stage is busy.
  final VoidCallback? onCancel;
  final String? cancelLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final failed = stage == ProcessingStage.failed;
    final ready = stage == ProcessingStage.ready;
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.all(AppSpaceTokens.s12),
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.circular(context.appRadii.lg),
        border: Border.all(color: colors.lineHairline),
      ),
      child: Row(
        children: <Widget>[
          AppPhoto(
            image: image,
            width: 56,
            height: 72,
            radius: context.appRadii.sm,
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(
                      color: failed ? colors.stateDanger : colors.textSecondary,
                    ),
                  ),
                const SizedBox(height: AppSpaceTokens.s8),
                if (failed)
                  const SizedBox.shrink()
                else if (ready)
                  Icon(
                    AppIcons.circleCheck,
                    size: AppIconTokens.sm,
                    color: colors.stateFits,
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadiusTokens.full),
                    child: SizedBox(
                      height: 4,
                      child: LinearProgressIndicator(
                        value: stage == ProcessingStage.uploading
                            ? progress
                            : null,
                        backgroundColor: colors.lineHairline,
                        color: colors.accentDefault,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (failed && onRetry != null)
            Button(
              label: retryLabel ?? context.l10n.screenRetry,
              onPressed: onRetry,
              kind: ButtonKind.secondary,
              size: ButtonSize.sm,
            )
          else if (onCancel != null && !ready)
            AppTapArea(
              onPressed: onCancel,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: cancelLabel ?? context.l10n.sheetCancel,
              builder: (context, state) => SizedBox.square(
                dimension: 44,
                child: Icon(
                  AppIcons.close,
                  size: AppIconTokens.sm,
                  color: colors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
