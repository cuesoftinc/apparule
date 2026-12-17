import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart'
    show FitViewport;
import 'package:apparule/src/features/tryon/domain/render_limit.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The render's own portrait ratio (768 x 1152), so the whole person shows.
const double tryOnPhotoAspect = 2 / 3;

/// The widest the picture's frame draws: 360 x 540.
const double kTryOnPhotoMaxWidth = 360;

/// The least height [tryOnPhotoRoom] shrinks the picture to; past it the page
/// scrolls to its note.
const double kTryOnPhotoMinHeight = 240;

/// The Photo and 3D control's row above the phone picture: 12 above, the 44
/// control, 12 below.
const double _tabsRoom = 12 + 44 + 12;

/// The height the phone Try On picture may take so that it and the whole of
/// its note under it show on the first screen, at any text size (the note's
/// lines are measured at the reader's text scale); never under
/// [kTryOnPhotoMinHeight]. Null outside a `FitScreenFrame`.
double? tryOnPhotoRoom(BuildContext context) {
  final viewport = FitViewport.maybeHeightOf(context);
  if (viewport == null) return null;
  final note =
      TextPainter(
        text: TextSpan(
          text: context.l10n.tryOnRealisticNote,
          style: context.appType.caption,
        ),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout(
        maxWidth: MediaQuery.sizeOf(context).width - 2 * AppSpaceTokens.s20,
      );
  final lines = note.height;
  note.dispose();
  final room = viewport - _tabsRoom - AppSpaceTokens.s12 - lines;
  return room < kTryOnPhotoMinHeight ? kTryOnPhotoMinHeight : room;
}

/// The rectangle of the photo-realistic picture: the render's 2:3 portrait,
/// centred, as wide as the room allows up to [kTryOnPhotoMaxWidth]. The
/// picture, its "Rendering…" skeleton and the loading skeleton are all drawn
/// in this one frame, so the page does not move when the picture lands.
///
/// With a [height] the frame is the largest 2:3 rectangle that fits that
/// height and the room's width, centred (the Measure tab's portrait in the
/// rectangle of its 3D stage): the picture drawn with [BoxFit.contain] fills
/// it exactly, so its Rendering skeleton stands on the same box. With a
/// [maxHeight] the portrait is no taller than that, and narrower to keep
/// its ratio ([tryOnPhotoRoom]: the phone page, where the note must show).
class TryOnPhotoFrame extends StatelessWidget {
  const TryOnPhotoFrame({
    required this.child,
    this.height,
    this.maxHeight,
    this.bare = false,
    super.key,
  });

  final Widget child;
  final double? height;
  final double? maxHeight;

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
              constraints: BoxConstraints(
                maxWidth: kTryOnPhotoMaxWidth,
                maxHeight: maxHeight ?? double.infinity,
              ),
              child: AspectRatio(aspectRatio: tryOnPhotoAspect, child: card),
            ),
          )
        : LayoutBuilder(
            builder: (context, box) {
              final width = math.min(fixed * tryOnPhotoAspect, box.maxWidth);
              return Center(
                child: SizedBox(
                  width: width,
                  height: width / tryOnPhotoAspect,
                  child: card,
                ),
              );
            },
          );
  }
}

/// The room under the picture for its note and the delete action, held
/// whether or not the action shows, so the picture never moves as it lands:
/// 12, two Caption lines and the 48 target.
const double kTryOnPhotoNoteHeight = 96;

/// The loading layout's picture: the frame and its sweep, nothing else.
class TryOnPhotoBones extends StatelessWidget {
  const TryOnPhotoBones({this.height, this.maxHeight, super.key});

  final double? height;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) => TryOnPhotoFrame(
    height: height,
    maxHeight: maxHeight,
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
    this.onAllowPhoto,
    this.onImageFailed,
    this.renderLimit,
    this.height,
    this.maxHeight,
    this.fit = BoxFit.cover,
    this.cutOut = false,
    this.platform,
    this.overlay,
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

  /// Opens the photo consent from [TryOnPhotoPhase.consentNeeded] and
  /// [TryOnPhotoPhase.declined]: the one way to be asked again after Not Now.
  final VoidCallback? onAllowPhoto;

  /// The picture's URL did not load (it may have expired): the screen asks
  /// for the picture again through Try Again.
  final VoidCallback? onImageFailed;

  /// Which limit refused the picture, for [TryOnPhotoPhase.rateLimited].
  final RenderLimit? renderLimit;

  /// A fixed frame height, in place of the portrait ratio.
  final double? height;

  /// The most the portrait may take ([TryOnPhotoFrame.maxHeight]).
  final double? maxHeight;
  final BoxFit fit;

  /// The ready picture is the person alone, drawn on the page's ground with
  /// no card (the Measure tab). A picture the server cut out (a PNG) shows
  /// as is; an older opaque one has its edges feathered into the page.
  final bool cutOut;
  final AppPlatform? platform;

  /// Drawn over the ready picture once it has drawn (the Measure rings),
  /// never over Rendering, a message or a picture that failed.
  final Widget? overlay;

  /// The real reason and when it lifts; the 24-hour cap has no Try Again,
  /// which cannot lift it. Without the API's details: the short-retry line.
  Widget _rateLimited(BuildContext context) {
    final l10n = context.l10n;
    final limit = renderLimit;
    final at = limit?.resetAt?.toLocal();
    if (limit == null || limit.reason == null || at == null) {
      return _Message(
        line: l10n.tryOnPhotoRateLimitedLine,
        onTryAgain: onTryAgain,
        platform: platform,
      );
    }
    final time = renderLimitResetText(
      at,
      Localizations.localeOf(context).toLanguageTag(),
    );
    final max = limit.max;
    return limit.isDay
        ? _Message(
            title: l10n.tryOnLimitDayTitle,
            line: max == null
                ? l10n.tryOnLimitDayNoMax(time)
                : l10n.tryOnLimitDay(max, time),
            platform: platform,
          )
        : _Message(
            line: l10n.tryOnLimitHour(time),
            onTryAgain: onTryAgain,
            platform: platform,
          );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final url = imageUrl;
    final standing = cutOut && phase == TryOnPhotoPhase.ready && url != null;
    return TryOnPhotoFrame(
      height: height,
      maxHeight: maxHeight,
      bare: standing,
      child: switch (phase) {
        TryOnPhotoPhase.ready when url != null => Semantics(
          label: semanticLabel,
          image: true,
          child: SkeletonImage(
            image: seedMediaImage(url, width: ImageWidth.screen),
            fit: fit,
            gapless: true,
            onError: onImageFailed,
            overlay: overlay,
            wrapPicture: (picture) => _Standing(
              cutOut: standing,
              transparent: isCutOutPicture(url),
              child: picture,
            ),
          ),
        ),
        TryOnPhotoPhase.failed => _Message(
          line: l10n.tryOnPhotoFailedLine,
          onTryAgain: onTryAgain,
          platform: platform,
        ),
        TryOnPhotoPhase.unavailable => _Message(
          line: l10n.tryOnPhotoUnavailableLine,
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
        TryOnPhotoPhase.rateLimited => _rateLimited(context),
        // Nothing is made until the photo is allowed, so nothing says it is
        // being made: the stage waits for the answer, with its own way in.
        TryOnPhotoPhase.consentNeeded || TryOnPhotoPhase.declined => _Message(
          line: l10n.tryOnConsentWaitingLine,
          actionLabel: l10n.tryOnConsentAskCta,
          onAction: onAllowPhoto,
          platform: platform,
        ),
        // While the Woman or Man question is open over the stage the
        // picture stands as made next: it is made the moment it is answered
        // (a question closed unanswered reads as failed, with Try Again).
        TryOnPhotoPhase.bodyChoiceNeeded ||
        TryOnPhotoPhase.rendering ||
        TryOnPhotoPhase.ready => _Rendering(previousUrl: url, fit: fit),
        // Deleted, and asked for again the moment the Photo view opens.
        TryOnPhotoPhase.removed => const ExcludeSemantics(
          child: SkeletonFill(),
        ),
        TryOnPhotoPhase.off => const SizedBox.shrink(),
      },
    );
  }
}

/// The moment a limit lifts in the reader's language: a clock time today,
/// with the weekday when it is another day.
String renderLimitResetText(DateTime at, String locale, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final sameDay =
      at.year == today.year && at.month == today.month && at.day == today.day;
  return (sameDay ? DateFormat.jm(locale) : DateFormat.E(locale).add_jm())
      .format(at);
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
                image: seedMediaImage(previous, width: ImageWidth.screen),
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
}) {
  final l10n = context.l10n;
  return showConfirmSheet(
    context,
    title: l10n.tryOnDeletePicture,
    body: portrait ? l10n.measurePortraitDeleteBody : l10n.tryOnDeleteBody,
    confirmLabel: l10n.tryOnDeleteConfirm,
    cancelLabel: l10n.tryOnDeleteCancel,
  );
}
