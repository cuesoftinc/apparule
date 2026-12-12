import 'dart:typed_data';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_page.dart';
import 'package:material_ui/material_ui.dart';

/// A capture state that says what happened and what to do (camera access,
/// the network, the safety check, a pause, a limit, no uploads), in the
/// capture family's shell: the Body Capture header with its back button on
/// the Ground.
///
/// Phone: the header over one centred state message. iPad (C84): the whole
/// window, the photo just taken (or the capture's body picture) beside the
/// copy in landscape and above it in portrait, the actions with the copy.
class CaptureStatePage extends StatelessWidget {
  const CaptureStatePage({
    required this.kind,
    required this.icon,
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    required this.onBack,
    this.secondaryLabel,
    this.onSecondary,
    this.photo,
    super.key,
  });

  /// The state for [problem]: what happened and what to do. Where sending
  /// again can help, [onRetry] is the first action and tape entry the second;
  /// otherwise tape entry is the way on. A pause or a limit shows the API's
  /// [message] as given, since it names its own end.
  factory CaptureStatePage.problem(
    BuildContext context, {
    required CaptureProblem problem,
    required VoidCallback onEnterManually,
    required VoidCallback onBack,
    VoidCallback? onRetry,
    VoidCallback? onOpenPrivacy,
    String? message,
    Uint8List? photo,
    String? clientName,
    Key? key,
  }) {
    final l10n = context.l10n;
    final name = clientName;
    final given = message != null && message.isNotEmpty ? message : null;
    final (kind, icon, title, body, canRetry) = switch (problem) {
      CaptureProblem.network => (
        StateMessageKind.error,
        AppIcons.alertCircle,
        name == null
            ? l10n.captureNetworkTitle
            : l10n.clientCaptureNetworkTitle(name),
        name == null
            ? l10n.captureNetworkBody
            : l10n.clientCaptureNetworkBody(name),
        true,
      ),
      CaptureProblem.measuring => (
        StateMessageKind.error,
        AppIcons.ruler,
        name == null
            ? l10n.captureMeasuringFailedTitle
            : l10n.clientCaptureMeasuringFailedTitle(name),
        name == null
            ? l10n.captureMeasuringFailedBody
            : l10n.clientCaptureMeasuringFailedBody(name),
        true,
      ),
      CaptureProblem.resultsUnreachable => (
        StateMessageKind.error,
        AppIcons.cloudOff,
        name == null
            ? l10n.captureResultsUnreachableTitle
            : l10n.clientCaptureResultsUnreachableTitle(name),
        name == null
            ? l10n.captureResultsUnreachableBody
            : l10n.clientCaptureResultsUnreachableBody(name),
        true,
      ),
      CaptureProblem.server => (
        StateMessageKind.error,
        AppIcons.alertCircle,
        l10n.captureServerErrorTitle,
        name == null
            ? l10n.captureServerErrorBody
            : l10n.clientCaptureServerErrorBody(name),
        true,
      ),
      CaptureProblem.safetyUnavailable => (
        StateMessageKind.error,
        AppIcons.alert,
        l10n.captureSafetyUnavailableTitle,
        name == null
            ? l10n.captureSafetyUnavailableBody
            : l10n.clientCaptureSafetyUnavailableBody(name),
        true,
      ),
      CaptureProblem.uploadsPaused => (
        StateMessageKind.error,
        AppIcons.pause,
        l10n.capturePausedTitle,
        given ??
            (name == null
                ? l10n.capturePausedBody
                : l10n.clientCapturePausedBody(name)),
        false,
      ),
      CaptureProblem.limited => (
        StateMessageKind.error,
        AppIcons.clock,
        l10n.captureLimitedTitle,
        given ?? l10n.captureLimitedBody,
        false,
      ),
      CaptureProblem.uploadsOff => (
        StateMessageKind.empty,
        Capability.uploadsImages.icon,
        Capability.uploadsImages.unavailableTitle(context.l10n),
        Capability.uploadsImages.unavailableBody(context.l10n),
        false,
      ),
      CaptureProblem.photoProcessingOff => (
        StateMessageKind.empty,
        AppIcons.lock,
        l10n.capturePhotoProcessingOffTitle,
        l10n.capturePhotoProcessingOffBody,
        false,
      ),
    };
    // The Privacy switch is the way on when it is what turned capture off;
    // tape entry stays beside it.
    if (problem == CaptureProblem.photoProcessingOff && onOpenPrivacy != null) {
      return CaptureStatePage(
        key: key,
        kind: kind,
        icon: icon,
        title: title,
        body: body,
        actionLabel: l10n.capturePhotoProcessingOffAction,
        onAction: onOpenPrivacy,
        secondaryLabel: l10n.captureEnterManually,
        onSecondary: onEnterManually,
        onBack: onBack,
        photo: photo,
      );
    }
    // Sending again is offered only where it can help and the caller can.
    final retry = canRetry && onRetry != null;
    return CaptureStatePage(
      key: key,
      kind: kind,
      icon: icon,
      title: title,
      body: body,
      actionLabel: retry ? l10n.captureTryAgain : l10n.captureEnterManually,
      onAction: retry ? onRetry : onEnterManually,
      secondaryLabel: retry ? l10n.captureEnterManually : null,
      onSecondary: retry ? onEnterManually : null,
      onBack: onBack,
      photo: photo,
    );
  }

  /// Error (a problem to act on) or empty (a part that is off).
  final StateMessageKind kind;
  final IconData icon;
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback onBack;

  /// The front photo when one was taken; the media of the iPad layout.
  final Uint8List? photo;

  /// The header's horizontal padding (AppHeader inline: 20 on iOS, 12 on
  /// Android), cancelled in the iPad top row so the back button meets the
  /// page margin like the other capture pages.
  static double _headerInset(BuildContext context) =>
      AppPlatform.resolve(context).isIos ? AppSpaceTokens.s20 : 12;

  Widget _header(BuildContext context) => AppHeader(
    title: context.l10n.captureHeaderTitle,
    onBack: onBack,
    backLabel: context.l10n.captureBack,
  );

  @override
  Widget build(BuildContext context) {
    if (context.windowClass.isCompact) return _compact(context);
    return _wide(context);
  }

  Widget _compact(BuildContext context) => Column(
    children: <Widget>[
      _header(context),
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
            ),
            child: Semantics(
              liveRegion: true,
              child: StateMessage(
                kind: kind,
                icon: icon,
                title: title,
                body: body,
                actionLabel: actionLabel,
                onAction: onAction,
                secondaryLabel: secondaryLabel,
                onSecondary: onSecondary,
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _wide(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final inset = _headerInset(context);
    final error = kind == StateMessageKind.error;
    final bytes = photo;
    return AdaptiveMediaPage(
      ground: colors.bgGround,
      topRow: LayoutBuilder(
        builder: (context, box) => OverflowBox(
          maxWidth: box.maxWidth + 2 * inset,
          minWidth: box.maxWidth + 2 * inset,
          child: _header(context),
        ),
      ),
      mediaBuilder: (context, _) => bytes == null
          ? Image(
              image: AssetImage(OnboardingPage.body.imageAsset),
              fit: BoxFit.cover,
              alignment: OnboardingPage.body.imageAlignment,
              excludeFromSemantics: true,
            )
          : Image(
              image: MemoryImage(bytes),
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
      copyBuilder: (context, _) => Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: error ? colors.bgRaised : colors.accentTint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: AppIconTokens.md,
                color: error ? colors.stateDanger : colors.accentDefault,
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s4),
            Text(
              title,
              style: type.display.copyWith(color: colors.textPrimary),
            ),
            Text(body, style: type.body.copyWith(color: colors.textSecondary)),
          ],
        ),
      ),
      actions: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Button(label: actionLabel, expand: true, onPressed: onAction),
          if (secondaryLabel != null && onSecondary != null)
            Button(
              label: secondaryLabel!,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: onSecondary,
            ),
        ],
      ),
    );
  }
}

/// A capture state as a whole screen, for a route that never opens the
/// camera (capture where photo uploads are off): the same shell as the
/// states inside the capture.
class CaptureStateScreen extends StatelessWidget {
  const CaptureStateScreen({required this.page, super.key});

  final CaptureStatePage page;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // The iPad page reaches the window's edges and keeps clear of its bars
    // itself.
    final wide = !context.windowClass.isCompact;
    return Scaffold(
      backgroundColor: colors.bgGround,
      body: wide ? page : SafeArea(child: page),
    );
  }
}
