import 'dart:async';

import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:apparule/src/core/ui/adaptive/modal_depth.dart';
import 'package:apparule/src/features/auth/data/age_gate.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/onboarding/data/onboarding_flag.dart';
import 'package:apparule/src/features/stories/data/story_proof.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNTabBarRouteObserver;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show NavigatorObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'router.g.dart';

/// The app router (mobile-implementation.md §5): typed routes, a
/// StatefulShellRoute tab shell, and one top-level auth redirect.
///
/// The redirect is LIVE (auth cutover): every route except `/signin`
/// gates behind sign-in, and a signed-in user never sees `/signin` —
/// replacing the legacy push-only Navigator 1.0 chains (CV-7).
/// `refreshListenable` is bound to the session provider, so sign-in and
/// sign-out re-evaluate the redirect without manual navigation.
///
/// A held account (13 to 17, no parent's approval yet) is kept on its Parent
/// Approval screen from every route, and leaves it once a parent approves.
///
/// A shared link (`/p/{id}` and the other paths in `share_link_routes.dart`)
/// opened while signed out is remembered through sign-in and the age step,
/// then opened in place of the feed.
///
/// A signed-out launch that has not yet left the first-run onboarding
/// (C36) is sent to `/welcome` first; leaving it flips the persisted flag
/// and the redirect then lands on `/signin`. A signed-in user is never
/// forced into it, and the route stays open so it can be replayed.
@Riverpod(keepAlive: true)
GoRouter router(Ref ref) {
  final sessionRefresh = ValueNotifier<int>(0);
  // The age answer read for the account that is signed in now; it is false from
  // the moment the session changes until the gate has read again.
  var ageRead = false;
  ref
    ..onDispose(sessionRefresh.dispose)
    // Another account (or none), not a new name or picture on this one: the
    // age gate reads again only then, so only then is its answer unread.
    ..listen(
      authSessionProvider.select((session) => session.value?.uid),
      (previous, next) {
        ageRead = false;
        sessionRefresh.value++;
      },
    )
    // The age answer is read for each account that signs in; the sign-in
    // redirect waits for it, so its landing re-evaluates the redirect.
    ..listen(ageGateProvider, (previous, next) {
      if (next.hasValue && !next.isLoading) ageRead = true;
      sessionRefresh.value++;
    })
    // The body step is owed until the account has chosen a body.
    ..listen(bodyGateProvider, (previous, next) {
      sessionRefresh.value++;
    })
    // The hold follows the account's approval as it is read again, and the
    // device remembers an account it read as needing no approval, so a cold
    // start that cannot read it yet lets in only that account.
    ..listen(parentClearedAccountProvider, (previous, next) {
      sessionRefresh.value++;
    })
    // The boot gate already waited for the first read, so it lands before
    // this router exists: fireImmediately records it too (after this build).
    ..listen(parentConsentStatusProvider, (previous, next) {
      final uid = ref.read(authSessionProvider).value?.uid;
      if (next case AsyncData(:final value) when uid != null) {
        unawaited(
          Future<void>.microtask(
            () => ref
                .read(parentClearedAccountProvider.notifier)
                .record(uid, held: value?.waiting ?? false),
          ),
        );
      }
      if (previous?.hasValue != next.hasValue ||
          previous?.value?.waiting != next.value?.waiting) {
        sessionRefresh.value++;
      }
    }, fireImmediately: true)
    // The onboarding flag is resolved by the boot gate; flipping it (Skip,
    // Get Started) re-evaluates the redirect.
    ..listen(onboardingSeenProvider, (previous, next) {
      sessionRefresh.value++;
    });
  final signInLocation = const SignInRoute().location;
  // The sign-in steps (Welcome, code) are one flow for the redirect.
  final signInLocations = <String>{
    signInLocation,
    const EmailCodeRoute().location,
  };
  final ageLocation = const AgeConsentRoute().location;
  final bodyLocation = const BodyChoiceRoute().location;
  final homeLocation = const HomeRoute().location;
  final onboardingLocation = const OnboardingRoute().location;
  final holdLocation = const ParentHoldRoute().location;
  // A shared link opened while signed out, kept until the visitor is in.
  String? pendingLink;
  late final GoRouter goRouter;
  // The redirect reads the router it belongs to.
  // ignore: join_return_with_assignment
  goRouter = GoRouter(
    routes: <RouteBase>[...$appRoutes, ...shareLinkRoutes],
    observers: <NavigatorObserver>[
      CNTabBarRouteObserver(),
      ModalDepthObserver(ref.read(modalDepthProvider)),
      ?ref.read(telemetryServiceProvider).navigatorObserver,
    ],
    initialLocation: storyProofRoute() ?? homeLocation,
    refreshListenable: sessionRefresh,
    redirect: (context, state) {
      // The restore gate lives ABOVE the router (ApparuleApp holds the
      // BootScreen until the silent restore resolves), so the session
      // value is settled by the first evaluation here; null is a real
      // signed-out answer, never an in-flight read.
      final signedIn = ref.read(authSessionProvider).value != null;
      final signingIn = signInLocations.contains(state.matchedLocation);
      if (!signedIn) {
        if (isShareLinkPath(state.matchedLocation)) {
          pendingLink = state.uri.toString();
        }
        // An unresolved flag reads as seen — the boot gate normally holds
        // the router until it lands, and a stranded onboarding is worse
        // than a skipped one.
        final onboardingSeen = ref.read(onboardingSeenProvider).value ?? true;
        if (!onboardingSeen) {
          return state.matchedLocation == onboardingLocation
              ? null
              : onboardingLocation;
        }
        return signingIn ? null : signInLocation;
      }
      // Held, or not read yet for an account this device has not seen
      // cleared: Parent Approval only (parentHeld fails closed).
      if (parentHeld(ref)) {
        // A new sign-in waits on its first read where it is: the hold is for
        // an account that read as needing approval, not a loading skeleton.
        if (signingIn && ref.read(parentConsentStatusProvider).isLoading) {
          return null;
        }
        return state.matchedLocation == holdLocation ? null : holdLocation;
      }
      // Every account that has not answered the age question answers it
      // before anything else, whatever this device saw before, on a sign-in
      // or a restored session alike. The answer is read for this account:
      // a read that fails lets it go on.
      final age = ref.read(ageGateProvider);
      final ageDone = age.isLoading || (age.value ?? true);
      if (!ageDone) {
        return state.matchedLocation == ageLocation ? null : ageLocation;
      }
      // An adult account that has not chosen a body is asked before the app.
      if (ref.read(bodyGateProvider).value ?? false) {
        return state.matchedLocation == bodyLocation ? null : bodyLocation;
      }
      if (signingIn || state.matchedLocation == holdLocation) {
        // A sign-in waits while this account's answer loads (a previous
        // account's answer may still be held).
        if (age.isLoading) return null;
        // A shopper lands on the feed after sign-up (R3), or on the link
        // they opened while signed out.
        return pendingLink ?? homeLocation;
      }
      // The link is reached: from here the router's own location is the link,
      // since a redirect leaves it at the sign-in and every refresh reads that.
      final link = pendingLink;
      if (link != null &&
          ageRead &&
          (state.uri.toString() == link ||
              state.matchedLocation == homeLocation)) {
        pendingLink = null;
        scheduleMicrotask(() => goRouter.go(link));
        return null;
      }
      return null;
    },
  );
  return goRouter;
}
