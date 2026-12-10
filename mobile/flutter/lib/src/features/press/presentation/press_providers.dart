import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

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
