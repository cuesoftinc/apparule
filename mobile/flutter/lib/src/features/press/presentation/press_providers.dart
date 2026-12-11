import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:url_launcher/url_launcher.dart';

/// The signed-in journalist's profile; null when the press role is off.
final FutureProvider<PressProfile?> myPressProvider =
    FutureProvider.autoDispose<PressProfile?>(
      (ref) => ref.watch(pressRepositoryProvider).myProfile(),
    );

final FutureProvider<List<Accreditation>> myAccreditationsProvider =
    FutureProvider.autoDispose<List<Accreditation>>(
      (ref) => ref.watch(pressRepositoryProvider).myAccreditations(),
    );

final FutureProvider<List<PressReplay>> pressReplaysProvider =
    FutureProvider.autoDispose<List<PressReplay>>(
      (ref) => ref.watch(pressRepositoryProvider).replays(),
    );

/// A press kit by owner: `designer:<username>` or `event:<id>`.
final FutureProviderFamily<PressKit, String> pressKitProvider = FutureProvider
    .autoDispose
    .family<PressKit, String>((ref, key) {
      final repo = ref.watch(pressRepositoryProvider);
      final (kind, id) = (key.split(':').first, key.split(':').last);
      return kind == 'event' ? repo.eventKit(id) : repo.designerKit(id);
    });

final FutureProviderFamily<List<Accreditation>, String>
eventAccreditationsProvider = FutureProvider.autoDispose
    .family<List<Accreditation>, String>(
      (ref, eventId) =>
          ref.watch(pressRepositoryProvider).eventAccreditations(eventId),
    );

/// The staff verification queue of one kind and state.
final FutureProviderFamily<
  List<StaffVerification>,
  (VerificationKind, VerificationStatus)
>
staffQueueProvider = FutureProvider.autoDispose
    .family<List<StaffVerification>, (VerificationKind, VerificationStatus)>(
      (ref, key) => ref
          .watch(pressRepositoryProvider)
          .staffQueue(kind: key.$1, state: key.$2),
    );

/// A press account's public profile by username.
final FutureProviderFamily<PressProfile, String> pressPublicProfileProvider =
    FutureProvider.autoDispose.family<PressProfile, String>(
      (ref, username) =>
          ref.watch(pressRepositoryProvider).publicProfile(username),
    );

/// A ticketed live show's press access for the signed-in journalist.
final FutureProviderFamily<PressAccess, String> pressAccessProvider =
    FutureProvider.autoDispose.family<PressAccess, String>(
      (ref, streamId) =>
          ref.watch(pressRepositoryProvider).liveAccess(streamId),
    );

/// Opens a press kit file's signed link in the browser, which saves it; a
/// test swaps it.
final Provider<Future<bool> Function(Uri url)> kitFileOpenerProvider =
    Provider<Future<bool> Function(Uri url)>(
      (ref) =>
          (url) => launchUrl(url, mode: LaunchMode.externalApplication),
    );
