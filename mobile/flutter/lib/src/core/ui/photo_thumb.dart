import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Photo Thumb` status axis (16:127).
enum AppPhotoStatus { passed, fix }

/// AppPhotoThumb — the Figma `Photo Thumb` set (16:127): a capture photo with
/// its [photoLabel] badge ("Front Photo") over a result badge ([resultLabel],
/// "All Checks Passed" or "1 Check to Fix"). It stretches to the width it is
/// given (Figma draws 171) over a 186 px photo.
class AppPhotoThumb extends StatelessWidget {
  const AppPhotoThumb({
    required this.photoLabel,
    required this.resultLabel,
    this.status = AppPhotoStatus.passed,
    this.image,
    this.semanticLabel,
    this.photoHeight = 186,
    super.key,
  });

  /// The photo's height: 186 on a phone, taller in a wide pane.
  final double photoHeight;

  final String photoLabel;
  final String resultLabel;
  final AppPhotoStatus status;
  final ImageProvider? image;

  /// Accessible description of the picture; decorative when null.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final fix = status == AppPhotoStatus.fix;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        AppPhotoSlot(
          height: photoHeight,
          image: image,
          semanticLabel: semanticLabel,
          child: PositionedDirectional(
            start: AppSpaceTokens.s10,
            bottom: AppSpaceTokens.s10,
            child: AppBadge(label: photoLabel),
          ),
        ),
        AppBadge(
          label: resultLabel,
          kind: fix ? AppBadgeKind.tight : AppBadgeKind.fitsYou,
        ),
      ],
    );
  }
}
