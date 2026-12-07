// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'email_sign_in_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The email request and code screens' ViewModel — owns the emailed-code
/// action state: idle → loading → idle/error. The request step leaves the
/// address and the API's answer in [EmailSignInDraft] for the code step;
/// the router's auth redirect takes over once a code is redeemed.

@ProviderFor(EmailSignInViewModel)
final emailSignInViewModelProvider = EmailSignInViewModelProvider._();

/// The email request and code screens' ViewModel — owns the emailed-code
/// action state: idle → loading → idle/error. The request step leaves the
/// address and the API's answer in [EmailSignInDraft] for the code step;
/// the router's auth redirect takes over once a code is redeemed.
final class EmailSignInViewModelProvider
    extends $AsyncNotifierProvider<EmailSignInViewModel, void> {
  /// The email request and code screens' ViewModel — owns the emailed-code
  /// action state: idle → loading → idle/error. The request step leaves the
  /// address and the API's answer in [EmailSignInDraft] for the code step;
  /// the router's auth redirect takes over once a code is redeemed.
  EmailSignInViewModelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'emailSignInViewModelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$emailSignInViewModelHash();

  @$internal
  @override
  EmailSignInViewModel create() => EmailSignInViewModel();
}

String _$emailSignInViewModelHash() =>
    r'68c1a73cb5badca3cd040607855a2d231aadb795';

/// The email request and code screens' ViewModel — owns the emailed-code
/// action state: idle → loading → idle/error. The request step leaves the
/// address and the API's answer in [EmailSignInDraft] for the code step;
/// the router's auth redirect takes over once a code is redeemed.

abstract class _$EmailSignInViewModel extends $AsyncNotifier<void> {
  FutureOr<void> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<void>, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<void>, void>,
              AsyncValue<void>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
