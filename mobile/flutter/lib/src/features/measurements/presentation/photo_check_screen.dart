import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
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
/// Figma, the others follow its wording. A designer capturing for a client
/// reads it naming [client].
_FixRow _fixRow(QcFailCode code, CapturePose pose, String? client) {
  final who = client;
  if (who != null) {
    final named = switch (code) {
      QcFailCode.noBody => (row: 0, title: 'We can’t see $who in the photo'),
      QcFailCode.partialBody => (
        row: 0,
        title: '$who’s whole body isn’t in frame',
      ),
      QcFailCode.tooFar => (row: 0, title: '$who is too far from the camera'),
      QcFailCode.notMeasurable => (
        row: 2,
        title: 'We couldn’t read $who’s measurements',
      ),
      QcFailCode.notFrontal => (row: 3, title: '$who isn’t facing the camera'),
      QcFailCode.armsPosition => (
        row: 3,
        title: pose == CapturePose.side
            ? 'Arms are hiding $who’s waist line'
            : 'Arms are too close to $who’s body',
      ),
      QcFailCode.notSideProfile => (
        row: 3,
        title: '$who isn’t turned side-on',
      ),
      _ => null,
    };
    if (named != null) return named;
  }
  return _fixRowOwn(code, pose);
}

_FixRow _fixRowOwn(QcFailCode code, CapturePose pose) => switch (code) {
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
String _fixDetail(
  QcFailCode code,
  CapturePose pose,
  String? message,
  String? client,
) {
  if (message != null && message.isNotEmpty && _beforeQc(code)) return message;
  final who = client != null;
  if (code == QcFailCode.armsPosition && pose == CapturePose.side) {
    return who
        ? 'Keep their arms straight down at their sides, then retake the '
              'side photo.'
        : 'Keep arms straight down at your sides, then retake the side photo.';
  }
  final guidance = who
      ? switch (code) {
          QcFailCode.armsPosition => 'Keep arms slightly away from their body',
          QcFailCode.notSideProfile => 'Turn their right side to the camera',
          QcFailCode.notMeasurable =>
            'We couldn’t read their measurements — retake in fitted clothes, '
                'arms slightly away, plain background',
          _ => code.guidanceFor(pose),
        }
      : code.guidanceFor(pose);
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
    this.clientName,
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

  /// The client a designer is capturing for; the copy names them.
  final String? clientName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    final both = code.failsBothPoses;
    final sideFails = both || pose == CapturePose.side;
    final frontFails = both || pose == CapturePose.front;
    final fix = _fixRow(code, pose, clientName);
    final beforeQc = _beforeQc(code);
    final showPassed = !both && !beforeQc && pose == CapturePose.side;
    // The front table runs first: a side failure means the front passed; a
    // front failure leaves the side unchecked. A refusal before QC checked
    // neither.
    final frontChecked = frontFails || (!beforeQc && pose == CapturePose.side);

    final name = clientName;
    final subtitle = both
        ? (name == null
              ? l10n.photoCheckSubtitleBoth
              : l10n.clientPhotoCheckSubtitleBoth(name))
        : beforeQc
        ? (pose == CapturePose.side
              ? l10n.photoCheckSubtitleGatewaySide
              : l10n.photoCheckSubtitleGatewayFront)
        : pose == CapturePose.side
        ? (code == QcFailCode.armsPosition
              ? (name == null
                    ? l10n.photoCheckSubtitleSideArms
                    : l10n.clientPhotoCheckSubtitleSideArms(name))
              : (name == null
                    ? l10n.photoCheckSubtitleSide
                    : l10n.clientPhotoCheckSubtitleSide(name)))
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
      detail: _fixDetail(code, pose, message, clientName),
      trailing: trailing,
    );

    if (!context.windowClass.isCompact) {
      return _wide(
        context,
        both: both,
        frontFails: frontFails,
        frontChecked: frontChecked,
        sideFails: sideFails,
        subtitle: subtitle,
        retakeLabel: retakeLabel,
        checks: <Widget>[
          Text(
            l10n.photoCheckWhatChecked,
            style: typography.label.copyWith(color: colors.textPrimary),
          ),
          if (showPassed || fix.row < 3)
            for (final (title, fixes) in rows)
              if (fixes)
                fixRow
              else if (showPassed)
                AppCheckRow(title: title, trailing: l10n.photoCheckBothPhotos),
          if (fix.row == 3) fixRow,
        ],
      );
    }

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
                _photos(
                  context,
                  gap: AppSpaceTokens.s12,
                  frontFails: frontFails,
                  frontChecked: frontChecked,
                  sideFails: sideFails,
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

  /// The check on a medium or expanded window (C84): the two photos large,
  /// beside the checks in landscape or across the width above them in
  /// portrait, the retake and manual entry at the end.
  Widget _wide(
    BuildContext context, {
    required bool both,
    required bool frontFails,
    required bool frontChecked,
    required bool sideFails,
    required String subtitle,
    required String retakeLabel,
    required List<Widget> checks,
  }) {
    final l10n = context.l10n;
    final window = MediaQuery.sizeOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final inset = margin - AppSpaceTokens.s16;
    final header = AppHeader(
      style: AppHeaderStyle.largeTitle,
      title: l10n.photoCheckTitle,
      eyebrow: l10n.captureStepCheck,
      heading: both ? l10n.photoCheckHeadingBoth : l10n.photoCheckHeading,
      subtitle: subtitle,
      onBack: onBack,
      backLabel: l10n.captureBack,
      trailing: AppHeaderAction(label: l10n.captureHelp, onPressed: onHelp),
    );
    final buttons = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Button(label: retakeLabel, expand: true, onPressed: onRetake),
        Button(
          label: l10n.captureEnterManually,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: onEnterManually,
        ),
      ],
    );
    Widget photos(double height) => _photos(
      context,
      gap: AppSpaceTokens.s16,
      frontFails: frontFails,
      frontChecked: frontChecked,
      sideFails: sideFails,
      height: height,
    );
    final checkList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s4,
      children: checks,
    );
    // The result badge under each photo and its gap, at the text size.
    final badge = MediaQuery.textScalerOf(context).scale(38);
    if (AdaptiveMetrics.isLandscape(window)) {
      final pane = AdaptiveMetrics.sidePaneWidth(window.width);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  margin,
                  margin,
                  0,
                  margin,
                ),
                child: photos(
                  (box.maxHeight - 2 * margin - badge).clamp(186.0, 900.0),
                ),
              ),
            ),
          ),
          SizedBox(
            width: pane,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: header,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      margin,
                      AppSpaceTokens.s8,
                      margin,
                      AppSpaceTokens.s16,
                    ),
                    child: checkList,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s8,
                    margin,
                    AppSpaceTokens.s24,
                  ),
                  child: buttons,
                ),
              ],
            ),
          ),
        ],
      );
    }
    final content = window.width - 2 * margin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: header,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              margin,
              AppSpaceTokens.s8,
              margin,
              AppSpaceTokens.s16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                photos((window.height * 0.42).roundToDouble()),
                const SizedBox(height: AppSpaceTokens.s24),
                checkList,
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            margin,
            AppSpaceTokens.s8,
            margin,
            AppSpaceTokens.s24,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SizedBox(
              width: AdaptiveMetrics.actionsColumnWidth(content),
              child: buttons,
            ),
          ),
        ),
      ],
    );
  }

  /// The front and side captures side by side, on every window.
  Widget _photos(
    BuildContext context, {
    required double gap,
    required bool frontFails,
    required bool frontChecked,
    required bool sideFails,
    double height = 186,
  }) {
    final l10n = context.l10n;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: gap,
      children: <Widget>[
        Expanded(
          child: _thumb(
            context,
            label: l10n.photoCheckFrontPhoto,
            bytes: frontBytes,
            fails: frontFails,
            checked: frontChecked,
            height: height,
          ),
        ),
        Expanded(
          child: _thumb(
            context,
            label: l10n.photoCheckSidePhoto,
            bytes: sideBytes,
            fails: sideFails,
            checked: sideFails,
            height: height,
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
    double height = 186,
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
            height: height,
            image: image,
            semanticLabel: label,
            child: PositionedDirectional(
              start: AppSpaceTokens.s10,
              bottom: AppSpaceTokens.s10,
              child: AppBadge(label: label),
            ),
          ),
          AppBadge(label: l10n.photoCheckNotChecked),
        ],
      );
    }
    return AppPhotoThumb(
      photoHeight: height,
      photoLabel: label,
      resultLabel: fails ? l10n.photoCheckOneToFix : l10n.photoCheckAllPassed,
      status: fails ? AppPhotoStatus.fix : AppPhotoStatus.passed,
      image: image,
      semanticLabel: label,
    );
  }
}
