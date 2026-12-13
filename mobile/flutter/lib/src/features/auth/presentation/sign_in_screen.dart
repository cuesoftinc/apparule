import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/domain/sign_in_identifier.dart';
import 'package:apparule/src/features/auth/presentation/auth_error_copy.dart';
import 'package:apparule/src/features/auth/presentation/auth_hero.dart';
import 'package:apparule/src/features/auth/presentation/email_sign_in_view_model.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Welcome screen (Figma `Welcome`, iOS 68:586 and Android 567:22985,
/// Light and Dark): the full-width hero photo with its media pill, the mark,
/// the promise, then Apple and Google, "or", one field for an email or a phone
/// number with one Continue button (R115) and the legal line. Apple is the
/// system sheet on iPhone and iPad and a browser tab elsewhere, Google is the
/// browser tab; Continue reads the kind of what was typed, sends the emailed
/// or texted code and pushes the code step (X-1: never a password).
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
  final TextEditingController _identifier = TextEditingController();
  IdentifierProblem? _problem;

  @override
  void dispose() {
    _identifier.dispose();
    super.dispose();
  }

  Future<void> _run(_Active which, Future<void> Function() action) async {
    setState(() => _active = which);
    await action();
    if (mounted) setState(() => _active = null);
  }

  /// Reads what was typed, and sends the emailed or texted code for it.
  Future<void> _continue({required bool phoneEnabled}) async {
    final resolved = resolveIdentifier(
      _identifier.text,
      region: ref.read(deviceRegionProvider),
      phoneEnabled: phoneEnabled,
    );
    if (!resolved.ok) {
      setState(() => _problem = resolved.problem);
      return;
    }
    setState(() => _problem = null);
    final sent = await ref
        .read(emailSignInViewModelProvider.notifier)
        .requestCode(resolved.value!, phone: resolved.isPhone);
    if (sent && mounted) await const EmailCodeRoute().push<void>(context);
  }

  void _onChanged(String _) {
    ref.read(emailSignInViewModelProvider.notifier).clearError();
    if (_problem != null) setState(() => _problem = null);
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
    final codeState = ref.watch(emailSignInViewModelProvider);
    final codeError = codeState.hasError ? codeState.error : null;
    final refusedAddress =
        codeError is AuthException &&
        codeError.code == AuthErrorCode.invalidEmail;
    final codeNotice = codeError != null && !refusedAddress
        ? authErrorCopy(l10n, codeError)
        : null;
    // Until the server answers, no method is offered: a button that may
    // lead to an error is never drawn.
    final providers = ref.watch(authProvidersProvider).value;
    final phoneEnabled = providers?.phone ?? false;
    final fieldError = switch (_problem) {
      IdentifierProblem.enter => l10n.signInErrorIdentifier,
      IdentifierProblem.email => l10n.signInErrorEmailFormat,
      IdentifierProblem.phone => l10n.signInErrorPhoneFormat,
      null => refusedAddress ? l10n.signInErrorEmailFormat : null,
    };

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
    final identifierField = AppTextField(
      label: phoneEnabled ? l10n.signInIdentifierLabel : l10n.signInEmailLabel,
      hintText: l10n.fieldHintEmail,
      controller: _identifier,
      errorText: fieldError,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.go,
      autofillHints: const <String>[
        AutofillHints.email,
        AutofillHints.telephoneNumber,
      ],
      onChanged: _onChanged,
      onSubmitted: (_) => _continue(phoneEnabled: phoneEnabled),
      // Continue sits under the field: both scroll clear of the keyboard.
      scrollPadding: AdaptiveMetrics.isLandscape(MediaQuery.sizeOf(context))
          ? null
          : const EdgeInsets.fromLTRB(20, 20, 20, 96),
    );
    final continueButton = Button(
      label: l10n.signInContinue,
      expand: true,
      platform: platform,
      loading: codeState.isLoading,
      loadingLabel: l10n.emailRequestSending,
      onPressed: () => _continue(phoneEnabled: phoneEnabled),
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
          if (providers.email || providers.phone) ...<Widget>[
            if (providers.apple || providers.google) const _OrDivider(),
            identifierField,
            continueButton,
          ],
          if (!providers.any)
            Text(
              l10n.signInUnavailable,
              textAlign: TextAlign.center,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
        ],
        if (notice ?? codeNotice case final shown?)
          Semantics(
            liveRegion: true,
            child: Text(
              shown,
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
        centredStack: true,
        portraitMediaShare: 0.4,
      );
    }

    return Scaffold(
      body: SafeArea(
        top: false,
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

/// The "or" between the provider buttons and the one field: a hairline, the
/// word, a hairline.
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        const Expanded(child: AppDivider()),
        Text(
          context.l10n.signInOr,
          style: theme.extension<AppTypography>()!.caption.copyWith(
            color: theme.extension<AppColors>()!.textSecondary,
          ),
        ),
        const Expanded(child: AppDivider()),
      ],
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
    final link = TextStyle(
      color: colors.accentPressed,
      decoration: TextDecoration.underline,
      decorationColor: colors.accentPressed,
    );
    return Text.rich(
      TextSpan(
        style: typography.caption.copyWith(color: colors.textSecondary),
        children: <InlineSpan>[
          TextSpan(text: '${l10n.welcomeLegalPrefix} '),
          TextSpan(
            text: l10n.welcomeLegalTerms,
            recognizer: _terms,
            style: link,
          ),
          TextSpan(text: ' ${l10n.welcomeLegalAnd} '),
          TextSpan(
            text: l10n.welcomeLegalPrivacy,
            recognizer: _privacy,
            style: link,
          ),
          TextSpan(text: l10n.welcomeLegalEnd),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
