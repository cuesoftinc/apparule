import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/presentation/auth_error_copy.dart';
import 'package:apparule/src/features/auth/presentation/auth_hero.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Welcome screen (Figma `Welcome`, iOS 68:586 and Android 567:22985,
/// Light and Dark): the full-width hero photo with its media pill, the mark,
/// the promise, then Apple, Google and Email and the legal line. Apple is the
/// system sheet on iPhone and iPad and a browser tab elsewhere, Google is the
/// browser tab; Email pushes the emailed-code request (X-1: never a password).
/// On a medium or expanded window it fills the screen (C84,
/// [AdaptiveMediaPage]): the hero across the top with the promise beside the
/// buttons in portrait, the hero down the left with the promise and the
/// buttons beside it in landscape.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

/// Which provider button was tapped, so only it shows the spinner.
enum _Active { google, apple }

class _SignInScreenState extends ConsumerState<SignInScreen> {
  _Active? _active;

  Future<void> _run(_Active which, Future<void> Function() action) async {
    setState(() => _active = which);
    await action();
    if (mounted) setState(() => _active = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final platform = AppPlatform.resolve(context, widget.platform);
    final state = ref.watch(signInViewModelProvider);
    final notice = state.hasError ? authErrorCopy(l10n, state.error) : null;
    final viewModel = ref.read(signInViewModelProvider.notifier);
    // Until the server answers, no method is offered: a button that may
    // lead to an error is never drawn.
    final providers = ref.watch(authProvidersProvider).value;

    final apple = ProviderAuthButton(
      label: l10n.signInContinueWithApple,
      provider: AppAuthProvider.apple,
      platform: platform,
      loading: state.isLoading && _active == _Active.apple,
      onPressed: () => _run(_Active.apple, viewModel.continueWithApple),
    );
    final google = ProviderAuthButton(
      label: l10n.signInContinueWithGoogle,
      provider: AppAuthProvider.google,
      platform: platform,
      loading: state.isLoading && _active == _Active.google,
      onPressed: () => _run(_Active.google, viewModel.continueWithGoogle),
    );
    final email = Button(
      label: l10n.signInContinueWithEmail,
      kind: ButtonKind.secondary,
      expand: true,
      platform: platform,
      onPressed: () => const EmailRequestRoute().push<void>(context),
    );

    final phone = Button(
      label: l10n.signInContinueWithPhone,
      kind: ButtonKind.secondary,
      expand: true,
      platform: platform,
      onPressed: () => unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const EmailRequestScreen(phone: true),
          ),
        ),
      ),
    );

    final promise = Column(
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        const BrandMark(size: 32),
        Text(
          l10n.welcomeHeading,
          textAlign: TextAlign.center,
          style: typography.title.copyWith(color: colors.textPrimary),
        ),
        Text(
          l10n.welcomePromise,
          textAlign: TextAlign.center,
          style: typography.body.copyWith(color: colors.textSecondary),
        ),
      ],
    );
    final methods = Column(
      spacing: AppSpaceTokens.s12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (providers != null) ...<Widget>[
          if (providers.apple) apple,
          if (providers.google) google,
          if (providers.email) email,
          if (providers.phone) phone,
          if (!providers.any)
            Text(
              l10n.signInUnavailable,
              textAlign: TextAlign.center,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
        ],
        if (notice != null)
          Semantics(
            liveRegion: true,
            child: Text(
              notice,
              textAlign: TextAlign.center,
              style: typography.caption.copyWith(color: colors.stateDanger),
            ),
          ),
        const _LegalLine(),
      ],
    );

    if (!context.windowClass.isCompact) {
      return AdaptiveMediaPage(
        mediaBuilder: (context, _) => _Hero(
          label: l10n.welcomeHeroLabel,
          pill: l10n.welcomeFitLabel,
          inset: AppSpaceTokens.s24,
        ),
        copyBuilder: (context, _) => Column(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            const BrandMark(size: 40),
            Text(
              l10n.welcomeHeading,
              textAlign: TextAlign.center,
              style: typography.display.copyWith(color: colors.textPrimary),
            ),
            Text(
              l10n.welcomePromise,
              textAlign: TextAlign.center,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
        actions: methods,
      );
    }

    return Scaffold(
      body: SafeArea(
        minimum: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
        child: CustomScrollView(
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // The slot grows with the screen but reports a 180 px
                  // intrinsic height, so a short screen scrolls instead of
                  // sizing the hero to the photo's full height.
                  Expanded(
                    child: SizedOverflowBox(
                      size: const Size(0, 180),
                      child: _Hero(
                        label: l10n.welcomeHeroLabel,
                        pill: l10n.welcomeFitLabel,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppLayoutTokens.pageMargin,
                      AppSpaceTokens.s24,
                      AppLayoutTokens.pageMargin,
                      AppSpaceTokens.s12,
                    ),
                    child: promise,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppLayoutTokens.pageMargin,
                      AppSpaceTokens.s12,
                      AppLayoutTokens.pageMargin,
                      0,
                    ),
                    child: methods,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The hero (Figma `Hero`, 544:16243): the photo across the full width,
/// cover-fitted from the top, with the media pill 16 px from the left and
/// bottom edges.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.label,
    required this.pill,
    this.inset = AppSpaceTokens.s16,
  });

  final String label;
  final String pill;

  /// The media pill's distance from the left and bottom edges.
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AuthHeroPhoto(label: label),
        PositionedDirectional(
          start: inset,
          bottom: inset,
          child: AppMediaPill(label: pill, icon: AppIcons.check),
        ),
      ],
    );
  }
}

/// The legal line (Figma 544:16269): one centred caption sentence whose
/// Terms of service and Privacy policy open the canonical Cuesoft policy in
/// the browser.
class _LegalLine extends StatefulWidget {
  const _LegalLine();

  @override
  State<_LegalLine> createState() => _LegalLineState();
}

class _LegalLineState extends State<_LegalLine> {
  static final Uri _termsUri = Uri.parse(kTermsUrl);
  static final Uri _privacyUri = Uri.parse(kPrivacyUrl);

  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => _open(_termsUri);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => _open(_privacyUri);

  Future<void> _open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Text.rich(
      TextSpan(
        style: typography.caption.copyWith(color: colors.textSecondary),
        children: <InlineSpan>[
          TextSpan(text: '${l10n.welcomeLegalPrefix} '),
          TextSpan(text: l10n.welcomeLegalTerms, recognizer: _terms),
          TextSpan(text: ' ${l10n.welcomeLegalAnd} '),
          TextSpan(text: l10n.welcomeLegalPrivacy, recognizer: _privacy),
          TextSpan(text: l10n.welcomeLegalEnd),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
