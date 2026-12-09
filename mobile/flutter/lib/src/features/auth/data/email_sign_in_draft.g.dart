// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_sign_in_draft.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Carries the request step's result to the code step (kept in memory only,
/// cleared once the code is redeemed).

@ProviderFor(EmailSignInDraft)
final emailSignInDraftProvider = EmailSignInDraftProvider._();

/// Carries the request step's result to the code step (kept in memory only,
/// cleared once the code is redeemed).
final class EmailSignInDraftProvider
    extends $NotifierProvider<EmailSignInDraft, EmailCodeDraft?> {
  /// Carries the request step's result to the code step (kept in memory only,
  /// cleared once the code is redeemed).
  EmailSignInDraftProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'emailSignInDraftProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$emailSignInDraftHash();

  @$internal
  @override
  EmailSignInDraft create() => EmailSignInDraft();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EmailCodeDraft? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EmailCodeDraft?>(value),
    );
  }
}

String _$emailSignInDraftHash() => r'90bf443098120b57bc334d8f3e938cb1ffa4901a';

/// Carries the request step's result to the code step (kept in memory only,
/// cleared once the code is redeemed).

abstract class _$EmailSignInDraft extends $Notifier<EmailCodeDraft?> {
  EmailCodeDraft? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<EmailCodeDraft?, EmailCodeDraft?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<EmailCodeDraft?, EmailCodeDraft?>,
              EmailCodeDraft?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
