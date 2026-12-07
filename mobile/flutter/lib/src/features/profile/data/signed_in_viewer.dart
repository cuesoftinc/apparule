import 'dart:async';

import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in account (`GET /api/v1/me`): who owns "my" content, the
/// shell's avatar and name, and whether designer-only screens open.
class SignedInViewer {
  const SignedInViewer({
    required this.username,
    required this.displayName,
    required this.isDesigner,
    this.avatarUrl,
  });

  final String username;
  final String displayName;
  final String? avatarUrl;
  final bool isDesigner;

  /// Whether [username] names this account.
  bool owns(String username) =>
      this.username.isNotEmpty && this.username == username;
}

/// The signed-in account from the profile and designer status. The dev
/// flavor's fake set overrides it with the sample persona.
final FutureProvider<SignedInViewer> signedInViewerProvider =
    FutureProvider.autoDispose<SignedInViewer>((ref) async {
      final me = await ref.watch(profileRepositoryProvider).me();
      final status = await ref.watch(earningsRepositoryProvider).status();
      final username = me?.username ?? '';
      return SignedInViewer(
        username: username,
        displayName: me?.displayName ?? username,
        avatarUrl: me?.avatarUrl,
        isDesigner: status.enabled,
      );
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
