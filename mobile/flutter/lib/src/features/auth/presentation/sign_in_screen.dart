import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:apparule/src/features/auth/data/auth_providers.dart';
import 'package:apparule/src/features/auth/presentation/auth_error_copy.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Welcome screen (Figma `Welcome`, iOS 68:586 and Android 69:632, Light
/// and Dark): the wordmark, the hero photo with its Fit Read-out, the
/// promise, then Apple, Google and Email (iOS order) or Google, Apple and
/// Email (Android order), and the legal links. Google and Apple go through
/// the system browser tab; Email pushes the emailed-code request (X-1:
/// never a password).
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
  static const String _heroAsset = 'assets/images/welcome_hero.jpg';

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
      icon: AppIcons.mail,
      expand: true,
      platform: platform,
      onPressed: () => const EmailRequestRoute().push<void>(context),
    );

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s12,
                      AppSpaceTokens.s20,
                      0,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: BrandWordmark(height: 32),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpaceTokens.s20,
                        AppSpaceTokens.s16,
                        AppSpaceTokens.s20,
                        0,
                      ),
                      // The slot grows with the screen but reports a 180 px
                      // intrinsic height, so a short screen scrolls instead
                      // of sizing the hero to the photo's full height.
                      child: SizedOverflowBox(
                        size: const Size(0, 180),
                        child: AppPhotoSlot(
                          image: const AssetImage(_heroAsset),
                          height: null,
                          radius: theme.extension<AppRadii>()!.xl,
                          semanticLabel: l10n.welcomeHeroLabel,
                          child: Positioned(
                            left: AppSpaceTokens.s16,
                            bottom: AppSpaceTokens.s16,
                            child: AppFitReadout(
                              title: l10n.welcomeFitTitle,
                              detail: l10n.welcomeFitDetail,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s16,
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.welcomeHeading,
                          style: typography.display.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpaceTokens.s8),
                        Text(
                          l10n.welcomePromise,
                          style: typography.body.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s8,
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s4,
                    ),
                    child: Column(
                      spacing: AppSpaceTokens.s12,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (providers != null) ...<Widget>[
                          if (platform.isIos) ...<Widget>[
                            if (providers.apple) apple,
                            if (providers.google) google,
                          ] else ...<Widget>[
                            if (providers.google) google,
                            if (providers.apple) apple,
                          ],
                          if (providers.email) email,
                          if (!providers.any)
                            Text(
                              l10n.signInUnavailable,
                              textAlign: TextAlign.center,
                              style: typography.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  if (notice != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpaceTokens.s20,
                        AppSpaceTokens.s8,
                        AppSpaceTokens.s20,
                        0,
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          notice,
                          textAlign: TextAlign.center,
                          style: typography.caption.copyWith(
                            color: colors.stateDanger,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s4,
                      AppSpaceTokens.s20,
                      AppSpaceTokens.s8,
                    ),
                    child: _LegalBlock(platform: platform),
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

/// The legal block: the caption line, then the Terms of service and Privacy
/// policy links, each a 36 px accent text control opening the canonical
/// Cuesoft policy in the browser.
class _LegalBlock extends StatelessWidget {
  const _LegalBlock({required this.platform});

  final AppPlatform platform;

  static final Uri _termsUri = Uri.parse('https://terms.cuesoft.io');
  static final Uri _privacyUri = Uri.parse('https://privacy.cuesoft.io');

  Future<void> _open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Column(
      children: <Widget>[
        Text(
          l10n.welcomeLegalPrefix,
          textAlign: TextAlign.center,
          style: typography.caption.copyWith(color: colors.textSecondary),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: <Widget>[
            _LegalLink(
              label: l10n.welcomeLegalTerms,
              platform: platform,
              onPressed: () => _open(_termsUri),
            ),
            _LegalLink(
              label: l10n.welcomeLegalPrivacy,
              platform: platform,
              onPressed: () => _open(_privacyUri),
            ),
          ],
        ),
      ],
    );
  }
}

/// One Figma legal link (68:634): a 36 px control with 8 px sides and the
/// platform radius, in accent-pressed text (iOS Button type, Android Body
/// Strong). The shared ghost `Button` has no 36 px iOS drawing at the Button
/// type, so this composes the shared press primitive instead.
class _LegalLink extends StatelessWidget {
  const _LegalLink({
    required this.label,
    required this.platform,
    required this.onPressed,
  });

  final String label;
  final AppPlatform platform;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final ios = platform.isIos;
    final radius = BorderRadius.circular(ios ? radii.md : radii.full);
    return AppPressable(
      onPressed: onPressed,
      builder: (context, state) => SizedBox(
        height: 36,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s8,
              ),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  style: (ios ? typography.button : typography.bodyStrong)
                      .copyWith(color: colors.accentPressed),
                ),
              ),
            ),
            ...appControlOverlays(context, state, radius: radius),
          ],
        ),
      ),
    );
  }
}
