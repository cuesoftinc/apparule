import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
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

/// The journalist's own passes, in pages.
class MyAccreditationsNotifier extends PagedNotifier<Accreditation> {
  @override
  Future<PagedPage<Accreditation>> fetchPage(String? cursor) =>
      ref.read(pressRepositoryProvider).myAccreditationsPage(cursor: cursor);

  @override
  Object keyOf(Accreditation item) => item.id;
}

final AsyncNotifierProvider<MyAccreditationsNotifier, PagedState<Accreditation>>
myAccreditationsProvider =
    AsyncNotifierProvider.autoDispose<
      MyAccreditationsNotifier,
      PagedState<Accreditation>
    >(MyAccreditationsNotifier.new);

/// The replays held for verified press, in pages.
class PressReplaysNotifier extends PagedNotifier<PressReplay> {
  @override
  Future<PagedPage<PressReplay>> fetchPage(String? cursor) =>
      ref.read(pressRepositoryProvider).replaysPage(cursor: cursor);

  @override
  Object keyOf(PressReplay item) => item.id;
}

final AsyncNotifierProvider<PressReplaysNotifier, PagedState<PressReplay>>
pressReplaysProvider =
    AsyncNotifierProvider.autoDispose<
      PressReplaysNotifier,
      PagedState<PressReplay>
    >(PressReplaysNotifier.new);

/// A press kit by owner: `designer:<username>` or `event:<id>`.
final FutureProviderFamily<PressKit, String> pressKitProvider = FutureProvider
    .autoDispose
    .family<PressKit, String>((ref, key) {
      final repo = ref.watch(pressRepositoryProvider);
      final (kind, id) = (key.split(':').first, key.split(':').last);
      return kind == 'event' ? repo.eventKit(id) : repo.designerKit(id);
    });

/// The requests for a pass to one event, in pages.
class EventAccreditationsNotifier extends PagedNotifier<Accreditation> {
  EventAccreditationsNotifier(this.eventId);

  final String eventId;

  @override
  Future<PagedPage<Accreditation>> fetchPage(String? cursor) => ref
      .read(pressRepositoryProvider)
      .eventAccreditationsPage(eventId, cursor: cursor);

  @override
  Object keyOf(Accreditation item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final eventAccreditationsProvider = AsyncNotifierProvider.autoDispose
    .family<EventAccreditationsNotifier, PagedState<Accreditation>, String>(
      EventAccreditationsNotifier.new,
    );

/// The staff verification queue of one kind and state, in pages.
class StaffQueueNotifier extends PagedNotifier<StaffVerification> {
  StaffQueueNotifier(this.key);

  final (VerificationKind, VerificationStatus) key;

  @override
  Future<PagedPage<StaffVerification>> fetchPage(String? cursor) => ref
      .read(pressRepositoryProvider)
      .staffQueuePage(kind: key.$1, state: key.$2, cursor: cursor);

  @override
  Object keyOf(StaffVerification item) =>
      '${item.kind.name}:${item.person.username}';
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final staffQueueProvider = AsyncNotifierProvider.autoDispose
    .family<
      StaffQueueNotifier,
      PagedState<StaffVerification>,
      (VerificationKind, VerificationStatus)
    >(StaffQueueNotifier.new);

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
