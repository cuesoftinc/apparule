import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the first-run onboarding (C36) has been left once. The app gate
/// waits for the persisted read before mounting the router, so the router's
/// synchronous redirect always sees a resolved value; Skip and Get Started
/// flip it for every later launch.
final onboardingSeenProvider = AsyncNotifierProvider<OnboardingSeenFlag, bool>(
  OnboardingSeenFlag.new,
);

class OnboardingSeenFlag extends AsyncNotifier<bool> {
  @override
  Future<bool> build() =>
      ref.watch(persistenceServiceProvider).readOnboardingSeen();

  Future<void> markSeen() async {
    await ref.read(persistenceServiceProvider).writeOnboardingSeen();
    state = const AsyncData<bool>(true);
  }
}
