import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// The render's own portrait ratio (768 x 1152), so the whole person shows.
const double tryOnPhotoAspect = 2 / 3;

/// The widest the picture's frame draws: 360 x 540.
const double kTryOnPhotoMaxWidth = 360;

/// The rectangle of the photo-realistic picture: the render's 2:3 portrait,
/// centred, as wide as the room allows up to [kTryOnPhotoMaxWidth]. The
/// picture, its "Rendering…" skeleton and the loading skeleton are all drawn
/// in this one frame, so the page does not move when the picture lands.
///
/// With a [height] the frame is that high and as wide as the room (the
/// Measure tab's portrait, in the rectangle of its 3D stage).
class TryOnPhotoFrame extends StatelessWidget {
  const TryOnPhotoFrame({
    required this.child,
    this.height,
    this.bare = false,
    super.key,
  });

  final Widget child;
  final double? height;

  /// No card: the child stands on the page's own ground.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final card = bare ? child : TryOnStageCard(child: child);
    final fixed = height;
    return fixed == null
        ? Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: kTryOnPhotoMaxWidth),
              child: AspectRatio(aspectRatio: tryOnPhotoAspect, child: card),
            ),
          )
        : SizedBox(height: fixed, child: card);
  }
}

/// The room under the picture for its note and the delete action, held
/// whether or not the action shows, so the picture never moves as it lands:
/// 12, two Caption lines and the 48 target.
const double kTryOnPhotoNoteHeight = 96;

/// The loading layout's picture: the frame and its sweep, nothing else.
class TryOnPhotoBones extends StatelessWidget {
  const TryOnPhotoBones({this.height, super.key});

  final double? height;

  @override
  Widget build(BuildContext context) => TryOnPhotoFrame(
    height: height,
    child: const ExcludeSemantics(child: SkeletonFill()),
  );
}

/// The picture of the shopper in the look, in its states: the picture, the
/// "Rendering…" skeleton (over the previous picture, dimmed, when there is
/// one), and a plain message with Try Again when it could not be made or the
/// server asked the app to slow down.
class TryOnPhotoStage extends StatelessWidget {
  const TryOnPhotoStage({
    required this.phase,
    required this.imageUrl,
    required this.semanticLabel,
    required this.onTryAgain,
    this.onChooseLook,
    this.onAddMeasurements,
    this.onImageFailed,
    this.height,
    this.fit = BoxFit.cover,
    this.cutOut = false,
    this.platform,
    super.key,
  });

  final TryOnPhotoPhase phase;
  final String? imageUrl;
  final String semanticLabel;
  final VoidCallback onTryAgain;

  /// The next step of [TryOnPhotoPhase.needsLook] and
  /// [TryOnPhotoPhase.needsPerson]; no button while null.
  final VoidCallback? onChooseLook;
  final VoidCallback? onAddMeasurements;

  /// The picture's URL did not load (it may have expired): the screen asks
  /// for the picture again through Try Again.
  final VoidCallback? onImageFailed;

  /// A fixed frame height, in place of the portrait ratio.
  final double? height;
  final BoxFit fit;

  /// The ready picture is the person alone, drawn on the page's ground with
  /// no card (the Measure tab). A picture the server cut out (a PNG) shows
  /// as is; an older opaque one has its edges feathered into the page.
  final bool cutOut;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final url = imageUrl;
    final standing = cutOut && phase == TryOnPhotoPhase.ready && url != null;
    return TryOnPhotoFrame(
      height: height,
      bare: standing,
      child: switch (phase) {
        TryOnPhotoPhase.ready when url != null => Semantics(
          label: semanticLabel,
          image: true,
          child: _Standing(
            cutOut: standing,
            transparent: isCutOutPicture(url),
            child: SkeletonImage(
              image: seedMediaImage(url),
              fit: fit,
              gapless: true,
              onError: onImageFailed,
            ),
          ),
        ),
        TryOnPhotoPhase.failed => _Message(
          line: l10n.tryOnPhotoFailedLine,
          onTryAgain: onTryAgain,
          platform: platform,
        ),
        TryOnPhotoPhase.needsLook => _Message(
          line: l10n.tryOnNeedsLookLine,
          title: l10n.tryOnNeedsLookTitle,
          actionLabel: l10n.tryOnNeedsLookCta,
          onAction: onChooseLook,
          platform: platform,
        ),
        TryOnPhotoPhase.needsPerson => _Message(
          line: l10n.tryOnNeedsPersonLine,
          actionLabel: l10n.createChooserMeasureTitle,
          onAction: onAddMeasurements,
          platform: platform,
        ),
        TryOnPhotoPhase.rateLimited => _Message(
          line: l10n.tryOnPhotoRateLimitedLine,
          onTryAgain: onTryAgain,
          platform: platform,
        ),
        _ => _Rendering(previousUrl: url, fit: fit),
      },
    );
  }
}

/// True for a picture the server cut out of its backdrop: a PNG (the older
/// pictures are opaque JPEGs).
bool isCutOutPicture(String url) =>
    (Uri.tryParse(url)?.path ?? url).toLowerCase().endsWith('.png');

/// The portrait on the page's ground: a cut-out as it is; an opaque picture
/// with its four edges faded out, so no box shows until it is made again.
class _Standing extends StatelessWidget {
  const _Standing({
    required this.cutOut,
    required this.transparent,
    required this.child,
  });

  final bool cutOut;
  final bool transparent;
  final Widget child;

  static const List<Color> _fade = <Color>[
    Color(0x00FFFFFF),
    Color(0xFFFFFFFF),
    Color(0xFFFFFFFF),
    Color(0x00FFFFFF),
  ];
  static const List<double> _stops = <double>[0, 0.12, 0.88, 1];

  Widget _feather(
    Widget child,
    AlignmentGeometry begin,
    AlignmentGeometry end,
  ) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) => LinearGradient(
      begin: begin,
      end: end,
      colors: _fade,
      stops: _stops,
    ).createShader(bounds),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    if (!cutOut || transparent) return child;
    return _feather(
      _feather(child, Alignment.centerLeft, Alignment.centerRight),
      Alignment.topCenter,
      Alignment.bottomCenter,
    );
  }
}

class _Rendering extends StatelessWidget {
  const _Rendering({this.previousUrl, this.fit = BoxFit.cover});

  final String? previousUrl;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final previous = previousUrl;
    return Semantics(
      liveRegion: true,
      label: '${l10n.tryOnRendering} ${l10n.tryOnRenderingLine}',
      excludeSemantics: true,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (previous != null)
            Opacity(
              opacity: 0.4,
              child: SkeletonImage(
                image: seedMediaImage(previous),
                fit: fit,
                gapless: true,
              ),
            ),
          Opacity(
            opacity: previous == null ? 1 : 0.7,
            child: const SkeletonFill(),
          ),
          Positioned(
            left: AppSpaceTokens.s16,
            right: AppSpaceTokens.s16,
            bottom: AppSpaceTokens.s16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                Text(
                  l10n.tryOnRendering,
                  textAlign: TextAlign.center,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                Text(
                  l10n.tryOnRenderingLine,
                  textAlign: TextAlign.center,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.line,
    required this.platform,
    this.title,
    this.actionLabel,
    this.onAction,
    this.onTryAgain,
  });

  final String line;
  final String? title;
  final AppPlatform? platform;

  /// A next step (its own label); Try Again when only [onTryAgain] is given.
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTryAgain;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final action = onAction ?? onTryAgain;
    final heading = title;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s16,
          children: <Widget>[
            if (heading != null)
              Text(
                heading,
                textAlign: TextAlign.center,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            Text(
              line,
              textAlign: TextAlign.center,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
            if (action != null)
              Button(
                label: actionLabel ?? context.l10n.tryOnErrorCta,
                onPressed: action,
                platform: platform,
              ),
          ],
        ),
      ),
    );
  }
}

/// The loading layout's room under the picture.
class TryOnPhotoNoteBones extends StatelessWidget {
  const TryOnPhotoNoteBones({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: kTryOnPhotoNoteHeight);
}

/// Under the picture: it is generated and the fit is judged in 3D, and,
/// when a picture is there, the way to delete it.
class TryOnPhotoNote extends StatelessWidget {
  const TryOnPhotoNote({this.onDelete, this.platform, super.key});

  /// Null while there is no picture to delete.
  final VoidCallback? onDelete;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kTryOnPhotoNoteHeight),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
            child: Text(
              l10n.tryOnRealisticNote,
              textAlign: TextAlign.center,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
          if (onDelete != null)
            Align(
              child: ButtonTouchTarget(
                child: Button(
                  label: l10n.tryOnDeletePicture,
                  kind: ButtonKind.ghost,
                  size: ButtonSize.sm,
                  onPressed: onDelete,
                  platform: platform,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The one-time consent for the shopper's own photo to go to the try-on
/// provider. True is Allow; Not Now, and closing the sheet, are false.
///
/// With [portrait] the sheet also says the photo is used to make the
/// Measure tab's portrait; the answer is the same one.
Future<bool> showTryOnConsentSheet(
  BuildContext context, {
  bool portrait = false,
}) async {
  final allowed = await Sheet.show<bool>(
    context,
    title: context.l10n.tryOnConsentTitle,
    child: _ConsentBody(portrait: portrait),
  );
  return allowed ?? false;
}

class _ConsentBody extends StatelessWidget {
  const _ConsentBody({required this.portrait});

  final bool portrait;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          portrait ? l10n.measurePortraitConsentBody : l10n.tryOnConsentBody,
          textAlign: TextAlign.center,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.tryOnConsentAllow,
          expand: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Button(
          label: l10n.tryOnConsentNotNow,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}

/// Delete This Picture asks first. True when the shopper confirms.
Future<bool> showTryOnDeleteSheet(
  BuildContext context, {
  bool portrait = false,
}) async {
  final confirmed = await Sheet.show<bool>(
    context,
    title: context.l10n.tryOnDeletePicture,
    child: _DeleteBody(portrait: portrait),
  );
  return confirmed ?? false;
}

class _DeleteBody extends StatelessWidget {
  const _DeleteBody({required this.portrait});

  final bool portrait;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          portrait ? l10n.measurePortraitDeleteBody : l10n.tryOnDeleteBody,
          textAlign: TextAlign.center,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.tryOnDeleteConfirm,
          kind: ButtonKind.destructive,
          expand: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Button(
          label: l10n.tryOnDeleteCancel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
