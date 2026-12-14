import 'dart:async';

import 'package:apparule/src/app/adaptive_host.dart';
import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/app/parent_consent_listener.dart';
import 'package:apparule/src/core/data/me_read_cache.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/ui/adaptive/orientation_policy.dart';
import 'package:apparule/src/core/ui/keyboard_dismiss.dart';
import 'package:apparule/src/core/ui/splash_mark.dart';
import 'package:apparule/src/core/ui/themed_system_bars.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/onboarding/data/onboarding_flag.dart';
import 'package:apparule/src/features/push/presentation/push_host.dart';
import 'package:apparule/src/routing/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// MaterialApp.router over the typed router, token themes (light + dark
/// from the same set, §7) switched by the persisted tri-state preference
/// (B7 Appearance), and the en-only l10n pipeline.
///
/// Boot gate: the silent session
/// restore is an ASYNC gate above the router — until the first session
/// value lands, the app renders the branded [BootScreen] instead of
/// mounting the router, so a signed-in relaunch never flashes C1 and a
/// signed-out boot reaches C1 only once the answer is known. A failed
/// restore reads as signed out (the repository contract already maps
/// restore errors to null; the error state here is a second net). The
/// persisted first-run onboarding flag (C36) is read behind the same gate,
/// so the first Flutter frame stays the splash until the router knows
/// whether to open onboarding, sign-in or home. A signed-in cold start also
/// waits behind it for the account's parent approval, unless this device
/// last read that account as needing none: the router then knows whether to
/// hold it on Parent Approval, and a held account never sees the app first.
/// The splash also waits for the server's capabilities report, at most
/// [kCapabilitiesWait] when an answer is kept from the last run (then it
/// opens on that), so the shell opens on the server's answer. With none kept
/// it waits for the read itself, which fails after
/// [CapabilitiesController.readTimeout], and only then draws the retry
/// state; Try Again shows the waiting splash again while it reads.
///
/// Splash hand-over (Figma Splash · Motion 450:1887): the splash holds for the
/// whole 720 ms animation even when the restore is faster, then the router
/// cross-fades in over it in 200 ms; under Reduce Motion it is a cut.
class ApparuleApp extends ConsumerStatefulWidget {
  const ApparuleApp({super.key});

  @override
  ConsumerState<ApparuleApp> createState() => _ApparuleAppState();
}

/// The router's fade-in over the splash.
const Duration kSplashHandOver = Duration(milliseconds: 200);

/// How long the splash waits for the server's capabilities report before
/// it opens on the answer kept from the last run (none kept: it waits for
/// the read to answer or fail).
const Duration kCapabilitiesWait = Duration(seconds: 3);

class _ApparuleAppState extends ConsumerState<ApparuleApp> {
  static const ValueKey<String> _bootKey = ValueKey<String>('boot');
  static const ValueKey<String> _routerKey = ValueKey<String>('router');

  late final bool _reduceMotion = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;
  Timer? _hold;
  Timer? _capabilitiesHold;

  /// Back in the foreground, the account is read fresh: whatever changed
  /// while the app was away (a parent's approval) shows at once.
  final AppLifecycleListener _foreground = AppLifecycleListener(
    onResume: MeReadCache.forgetAnswers,
  );
  bool _splashSettled = false;
  bool _routerShown = false;
  bool _capabilitiesWaited = false;

  /// Once the shell has opened on an answer it stays open.
  bool _capabilitiesReady = false;

  @override
  void initState() {
    super.initState();
    if (!ref.read(capabilitiesProvider).settled) {
      _capabilitiesHold = Timer(kCapabilitiesWait, () {
        if (mounted) setState(() => _capabilitiesWaited = true);
      });
    }
    if (_reduceMotion) {
      _splashSettled = true;
    } else {
      _hold = Timer(kSplashSettled, () {
        if (mounted) setState(() => _splashSettled = true);
      });
    }
  }

  @override
  void dispose() {
    _hold?.cancel();
    _capabilitiesHold?.cancel();
    _foreground.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final capabilities = ref.watch(capabilitiesProvider);
    final session = ref.watch(authSessionProvider);
    ref.listen(
      authSessionProvider,
      (_, next) =>
          ref.read(telemetryServiceProvider).setAccount(next.value?.uid),
    );
    final onboardingSeen = ref.watch(onboardingSeenProvider);
    final themeMode = ref.watch(themeModeControllerProvider);
    final locale = ref.watch(localeControllerProvider);
    final uid = session.value?.uid;
    // iOS: a purchase left unfinished by an earlier run is delivered once the
    // account is signed in; the store hands it back when this starts.
    if (uid != null && ref.watch(iapActiveProvider)) {
      ref.watch(iapDeliveryProvider);
    }
    // The first read of the approval: settled once it has a value or an
    // error (offline: the router then holds any account not cleared here).
    var approvalUnread = false;
    if (!_routerShown && uid != null) {
      final approval = ref.watch(parentConsentStatusProvider);
      final cleared = ref.watch(parentClearedAccountProvider);
      approvalUnread =
          !(approval.hasValue || approval.hasError) &&
          (cleared.isLoading || cleared.value != uid);
    }
    final restoring =
        session.isLoading || onboardingSeen.isLoading || approvalUnread;
    final answered = capabilities.settled || _capabilitiesWaited;
    if (answered && capabilities.known != null) _capabilitiesReady = true;
    // Only a read that failed, with no new one running, admits the retry.
    final unreachable = !_capabilitiesReady && !capabilities.answering;
    final Widget app;
    if (restoring || !_splashSettled || !_capabilitiesReady) {
      app = MaterialApp(
        key: _bootKey,
        onGenerateTitle: (context) => context.l10n.appTitle,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            ThemedSystemBars(child: _formatLocaleBuilder(context, child)),
        home: BootScreen(
          unreachable: unreachable && !restoring && _splashSettled,
        ),
      );
    } else {
      _routerShown = true;
      final router = ref.watch(routerProvider);
      app = MaterialApp.router(
        key: _routerKey,
        onGenerateTitle: (context) => context.l10n.appTitle,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => ThemedSystemBars(
          child: ParentConsentListener(
            child: PushHost(
              router: router,
              child: AdaptiveHost(
                router: router,
                child: KeyboardDismiss(
                  child: _formatLocaleBuilder(context, child),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return OrientationPolicyHost(
      child: AnimatedSwitcher(
        duration: _reduceMotion ? Duration.zero : kSplashHandOver,
        switchInCurve: AppMotion.standard.standardEasing,
        // Only the router fades in; the splash stays opaque underneath, so the
        // ground never dips and the feed never shows through the mark.
        transitionBuilder: (child, animation) => child.key == _bootKey
            ? child
            : FadeTransition(opacity: animation, child: child),
        child: app,
      ),
    );
  }
}

/// Points the date, number and money writers at the language the app shows.
Widget _formatLocaleBuilder(BuildContext context, Widget? child) {
  FormatLocale.language = Localizations.localeOf(context).languageCode;
  return child ?? const SizedBox.shrink();
}
