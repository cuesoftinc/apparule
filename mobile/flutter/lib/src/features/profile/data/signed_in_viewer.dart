import 'dart:async';

import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/api_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:apparule/src/core/data/api_viewer.dart' show SignedInViewer;

/// The one `GET /me` reader. It rebuilds only when the session's account
/// changes (not while the session loads or its token refreshes), so no
/// repository keeps another account's identity or per-session caches across
/// a sign-out and a sign-in.
final Provider<ApiViewer> apiViewerProvider = Provider<ApiViewer>((ref) {
  ref.watch(authSessionProvider.select((session) => session.value?.uid));
  return ApiViewer(ref.watch(apiClientProvider));
});

/// The signed-in account for screens, from [apiViewerProvider]'s one read.
/// Invalidating it reads `/me` again (after a profile edit or a designer
/// switch). The dev flavor's fake set overrides it with the sample persona.
final FutureProvider<SignedInViewer> signedInViewerProvider =
    FutureProvider<SignedInViewer>((ref) {
      final viewer = ref.watch(apiViewerProvider);
      ref.onDispose(viewer.forget);
      return viewer.me();
    });

/// Whether comment, stream or story author [username] is the signed-in
/// account; false once the account cannot be read.
Future<bool> viewerOwns(ProviderContainer container, String username) async {
  final answer = Completer<bool>();
  void settle(AsyncValue<SignedInViewer> state) {
    if (answer.isCompleted) return;
    if (state.hasValue) {
      answer.complete(state.requireValue.owns(username));
    } else if (state.hasError) {
      answer.complete(false);
    }
  }

  final subscription = container.listen(
    signedInViewerProvider,
    (_, next) => settle(next),
  );
  try {
    settle(subscription.read());
    return await answer.future;
  } finally {
    subscription.close();
  }
}
