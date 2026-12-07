import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/check_row.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/photo_thumb.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Which of the four checklist rows a QC code turns into a fix: 0 whole body
/// in frame, 1 even light, 2 plain background, 3 its own row.
typedef _FixRow = ({int row, String title});

/// The title of the Fix row for [code]; only the side arms case is drawn in
/// Figma, the others follow its wording.
_FixRow _fixRow(QcFailCode code, CapturePose pose) => switch (code) {
  QcFailCode.noBody => (row: 0, title: 'We can’t see you in the photo'),
  QcFailCode.partialBody => (row: 0, title: 'Your whole body isn’t in frame'),
  QcFailCode.tooFar => (row: 0, title: 'You are too far from the camera'),
  QcFailCode.poorLighting => (row: 1, title: 'The light is too harsh or dim'),
  QcFailCode.multipleBodies => (row: 2, title: 'More than one person in frame'),
  QcFailCode.notMeasurable => (
    row: 2,
    title: 'We couldn’t read your measurements',
  ),
  QcFailCode.undecodableImage => (row: 3, title: 'The photo couldn’t be read'),
  QcFailCode.lowResolution => (row: 3, title: 'The photo is too low quality'),
  QcFailCode.blurry => (row: 3, title: 'The photo is blurry'),
  QcFailCode.notFrontal => (row: 3, title: 'You aren’t facing the camera'),
  QcFailCode.cameraTilt => (row: 3, title: 'The phone is tilted'),
  QcFailCode.armsPosition => (
    row: 3,
    title: pose == CapturePose.side
        ? 'Arms are hiding your waist line'
        : 'Arms are too close to your body',
  ),
  QcFailCode.notSideProfile => (row: 3, title: 'You aren’t turned side-on'),
  QcFailCode.refusedUnsafe => (
    row: 3,
    title: 'It didn’t pass the safety check',
  ),
};

/// Codes the upload gateway answers before the quality check runs: nothing
/// was checked for quality, so no row or photo is shown as passed.
bool _beforeQc(QcFailCode code) =>
    code == QcFailCode.refusedUnsafe || code == QcFailCode.undecodableImage;

/// The guidance line under the Fix row; a gateway refusal shows the gateway's
/// own sentence as given (flows/upload-gate.md).
String _fixDetail(QcFailCode code, CapturePose pose, String? message) {
  if (message != null && message.isNotEmpty && _beforeQc(code)) return message;
  if (code == QcFailCode.armsPosition && pose == CapturePose.side) {
    return 'Keep arms straight down at your sides, then retake the side photo.';
  }
  final guidance = code.guidanceFor(pose);
  return guidance.endsWith('.') ? guidance : '$guidance.';
}

/// Photo Check, Figma `Capture · Checking` (27:292, 37:478): the quality-check
/// result of the two photos with one Fix row (first failure only) and the
/// retake button. [pose] is the failing photo; `not_measurable` fails both.
class PhotoCheckView extends StatelessWidget {
  const PhotoCheckView({
    required this.code,
    required this.pose,
    required this.onBack,
    required this.onHelp,
    required this.onRetake,
    required this.onEnterManually,
    this.frontBytes,
    this.sideBytes,
    this.message,
    super.key,
  });

  final QcFailCode code;
  final CapturePose pose;

  /// The gateway's sentence for a refusal it answers before QC.
  final String? message;
  final Uint8List? frontBytes;
  final Uint8List? sideBytes;
  final VoidCallback onBack;
  final VoidCallback onHelp;
  final VoidCallback onRetake;
  final VoidCallback onEnterManually;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    final both = code.failsBothPoses;
    final sideFails = both || pose == CapturePose.side;
    final frontFails = both || pose == CapturePose.front;
    final fix = _fixRow(code, pose);
    final beforeQc = _beforeQc(code);
    final showPassed = !both && !beforeQc && pose == CapturePose.side;

    final subtitle = both
        ? l10n.photoCheckSubtitleBoth
        : beforeQc
        ? (pose == CapturePose.side
              ? l10n.photoCheckSubtitleGatewaySide
              : l10n.photoCheckSubtitleGatewayFront)
        : pose == CapturePose.side
        ? (code == QcFailCode.armsPosition
              ? l10n.photoCheckSubtitleSideArms
              : l10n.photoCheckSubtitleSide)
        : l10n.photoCheckSubtitleFront;
    final retakeLabel = both
        ? l10n.photoCheckRetakeBoth
        : pose == CapturePose.side
        ? l10n.photoCheckRetakeSide
        : l10n.photoCheckRetakeFront;
    final trailing = both
        ? l10n.photoCheckBothPhotos
        : pose == CapturePose.side
        ? l10n.photoCheckSidePhotoTrailing
        : l10n.photoCheckFrontPhotoTrailing;

    final rows = <(String, bool)>[
      (l10n.photoCheckRowBody, fix.row == 0),
      (l10n.photoCheckRowLight, fix.row == 1),
      (l10n.photoCheckRowBackground, fix.row == 2),
    ];
    final fixRow = AppCheckRow(
      status: AppCheckStatus.fix,
      title: fix.title,
      detail: _fixDetail(code, pose, message),
      trailing: trailing,
    );

    return Column(
      children: <Widget>[
        AppHeader(
          style: AppHeaderStyle.largeTitle,
          title: l10n.photoCheckTitle,
          eyebrow: l10n.captureStepCheck,
          heading: both ? l10n.photoCheckHeadingBoth : l10n.photoCheckHeading,
          subtitle: subtitle,
          onBack: onBack,
          backLabel: l10n.captureBack,
          trailing: AppHeaderAction(label: l10n.captureHelp, onPressed: onHelp),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: AppSpaceTokens.s4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s12,
                  children: <Widget>[
                    Expanded(
                      child: _thumb(
                        context,
                        label: l10n.photoCheckFrontPhoto,
                        bytes: frontBytes,
                        fails: frontFails,
                        // The front table runs first: a side failure means
                        // the front passed; a front failure leaves the side
                        // unchecked. A refusal before QC checked neither.
                        checked:
                            frontFails ||
                            (!beforeQc && pose == CapturePose.side),
                      ),
                    ),
                    Expanded(
                      child: _thumb(
                        context,
                        label: l10n.photoCheckSidePhoto,
                        bytes: sideBytes,
                        fails: sideFails,
                        checked: sideFails,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                Text(
                  l10n.photoCheckWhatChecked,
                  style: typography.label.copyWith(color: colors.textPrimary),
                ),
                if (showPassed || fix.row < 3)
                  for (final (title, fixes) in rows)
                    if (fixes)
                      fixRow
                    else if (showPassed)
                      AppCheckRow(
                        title: title,
                        trailing: l10n.photoCheckBothPhotos,
                      ),
                if (fix.row == 3) fixRow,
                const SizedBox(height: AppSpaceTokens.s12),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s20,
            vertical: AppSpaceTokens.s4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Button(label: retakeLabel, expand: true, onPressed: onRetake),
              // The MI-13 escape for a check that never clears.
              Button(
                label: l10n.captureEnterManually,
                kind: ButtonKind.secondary,
                expand: true,
                onPressed: onEnterManually,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _thumb(
    BuildContext context, {
    required String label,
    required Uint8List? bytes,
    required bool fails,
    required bool checked,
  }) {
    final l10n = context.l10n;
    final image = bytes == null ? null : MemoryImage(bytes);
    if (!checked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          AppPhotoSlot(
            height: 186,
            image: image,
            semanticLabel: label,
            child: Positioned(
              left: AppSpaceTokens.s10,
              bottom: AppSpaceTokens.s10,
              child: AppBadge(label: label),
            ),
          ),
          AppBadge(label: l10n.photoCheckNotChecked),
        ],
      );
    }
    return AppPhotoThumb(
      photoLabel: label,
      resultLabel: fails ? l10n.photoCheckOneToFix : l10n.photoCheckAllPassed,
      status: fails ? AppPhotoStatus.fix : AppPhotoStatus.passed,
      image: image,
      semanticLabel: label,
    );
  }
}
