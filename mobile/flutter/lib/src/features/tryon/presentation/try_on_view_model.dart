import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// Try On's ViewModel for one post: the look, and the fit of each of its
/// regions read against the customer's own body. A garment's bust or chest
/// point reads the body's own torso measure; no body means no read-outs.
final FutureProviderFamily<TryOnData, String> tryOnViewModelProvider =
    FutureProvider.autoDispose.family<TryOnData, String>((ref, postId) async {
      final look = await ref.watch(tryOnRepositoryProvider).look(postId);
      final body = await ref.watch(bodyRepositoryProvider).currentBody();
      final readouts = <TryOnReadout>[];
      if (body != null) {
        for (final point in look.fitPoints) {
          final cm = body.measurementAt(_bodyRegion(point.region, body));
          if (cm == null) continue;
          readouts.add(
            TryOnReadout(
              region: _bodyRegion(point.region, body),
              bodyCm: cm,
              fit: fitFor(cm, point.garmentMaxCm),
            ),
          );
        }
      }
      return TryOnData(look: look, body: body, readouts: readouts);
    });

/// A bust point on a chest body reads the chest, and the other way round.
BodyRegion _bodyRegion(BodyRegion region, BodyProfile body) =>
    (region == BodyRegion.bust || region == BodyRegion.chest)
    ? body.torsoRegion
    : region;
