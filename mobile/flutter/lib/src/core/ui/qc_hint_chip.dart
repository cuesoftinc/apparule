import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `QCHintChip` set's `code` axis (62:634) — 1:1 with the
/// capture-qc.md §1–2 fail codes, `not_side_profile` included (M-10
/// side-pose QC) and `not_measurable`, the estimator's own refusal. Each
/// value carries its canonical guidance copy (flows/vault.md QC-failures
/// row, verbatim — the same strings the 422 envelope carries) and the glyph
/// naming the failure family; `arms_position` copy is pose-contextual
/// (front clearance vs side relaxed) via [guidanceFor].
enum QcFailCode {
  noBody('no_body', AppIcons.user),
  multipleBodies('multiple_bodies', AppIcons.user),
  partialBody('partial_body', AppIcons.ruler),
  undecodableImage('undecodable_image', AppIcons.close),
  lowResolution('low_resolution', AppIcons.camera),
  poorLighting('poor_lighting', AppIcons.camera),
  blurry('blurry', AppIcons.camera),
  notFrontal('not_frontal', AppIcons.user),
  cameraTilt('camera_tilt', AppIcons.camera),
  armsPosition('arms_position', AppIcons.user),
  tooFar('too_far', AppIcons.search),
  notSideProfile('not_side_profile', AppIcons.user),
  notMeasurable('not_measurable', AppIcons.camera),

  /// The upload gate's safety check refused the photo (flows/upload-gate.md);
  /// the copy is the gateway's sentence for a measurement photo.
  refusedUnsafe('refused_unsafe', AppIcons.close);

  const QcFailCode(this.wireName, this.icon);

  /// The capture-qc.md wire code (`POST /measure` 422 envelope).
  final String wireName;

  final IconData icon;

  /// The code is about the two photos together (the estimator's refusal),
  /// so the retake is both poses, not the one the envelope names.
  bool get failsBothPoses => this == QcFailCode.notMeasurable;

  /// One actionable retake instruction, surfaced first-failure-only, never
  /// a stacked list (capture-qc.md reporting rule).
  String guidance(AppLocalizations l10n) => switch (this) {
    noBody => l10n.measureHintNoBody,
    multipleBodies => l10n.measureHintMultipleBodies,
    partialBody => l10n.measureHintPartialBody,
    undecodableImage => l10n.measureHintUndecodable,
    lowResolution => l10n.measureHintLowResolution,
    poorLighting => l10n.measureHintPoorLighting,
    blurry => l10n.measureHintBlurry,
    notFrontal => l10n.measureHintNotFrontal,
    cameraTilt => l10n.measureHintCameraTilt,
    armsPosition => l10n.measureHintArmsPosition,
    tooFar => l10n.measureHintTooFar,
    notSideProfile => l10n.measureHintNotSideProfile,
    notMeasurable => l10n.measureHintNotMeasurable,
    refusedUnsafe => l10n.measureHintRefusedUnsafe,
  };

  /// Pose-contextual guidance (capture-qc.md §2: `arms_position` copy is
  /// per pose; on the side pose the arms rule inverts to relaxed); every
  /// other code reads the same on both poses.
  String guidanceFor(AppLocalizations l10n, CapturePose pose) =>
      this == QcFailCode.armsPosition && pose == CapturePose.side
      ? l10n.measureHintArmsRelaxed
      : guidance(l10n);

  /// Maps a wire code (`not_frontal`) to its enum value; `null` when the
  /// code is unknown (forward-compatible with additive QC codes).
  static QcFailCode? fromWireName(String name) {
    for (final code in values) {
      if (code.wireName == name) return code;
    }
    return null;
  }
}

/// QCHintChip — the Figma `QCHintChip` set (62:634); web sibling
/// `QCHintChip.tsx`. Inverse surface (text-token fill, bg-token content —
/// the Toast technique), 13px semibold, pill radius. Consumed by the C6
/// QC states through the CaptureOverlay's qc-hint slot; [pose] picks the
/// pose-contextual `arms_position` copy (M-10).
class QCHintChip extends StatelessWidget {
  const QCHintChip({
    required this.code,
    this.pose = CapturePose.front,
    super.key,
  });

  final QcFailCode code;

  /// The failing pose — `arms_position` guidance is per pose.
  final CapturePose pose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s12,
          vertical: AppSpaceTokens.s8,
        ),
        decoration: BoxDecoration(
          color: colors.text,
          borderRadius: BorderRadius.circular(radii.pill),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: AppFixedColors.shadowChip,
              offset: Offset(0, 4),
              blurRadius: 6,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(code.icon, size: AppIconTokens.small, color: colors.bg),
            const SizedBox(width: AppSpaceTokens.s8),
            Flexible(
              child: Text(
                code.guidanceFor(context.l10n, pose),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.caption13.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.bg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
