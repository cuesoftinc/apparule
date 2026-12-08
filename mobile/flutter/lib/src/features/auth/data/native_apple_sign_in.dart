import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// AppDelegate answers this channel with AuthenticationServices: `isAvailable`
/// and `signIn {nonce}`, the system Sign in with Apple sheet.
const MethodChannel nativeAppleChannel = MethodChannel(
  'io.cuesoft.apparule/apple_sign_in',
);

/// What the system sheet returned for one authorization. Apple sends the
/// name only the first time a person authorizes the app.
@immutable
class NativeAppleCredential {
  const NativeAppleCredential({
    required this.identityToken,
    required this.authorizationCode,
    this.givenName,
    this.familyName,
  });

  final String identityToken;
  final String authorizationCode;
  final String? givenName;
  final String? familyName;
}

/// The person closed the sheet.
class NativeAppleCanceled implements Exception {
  const NativeAppleCanceled();
}

/// Sign in with Apple through the platform's own sheet (Face ID or Touch ID
/// on iPhone and iPad). [available] is false where the build cannot show it:
/// Android, web, and the dev build, whose App ID has no Sign in with Apple.
abstract class NativeAppleSignIn {
  Future<bool> available();

  /// Shows the sheet with [nonce] on the request; the identity token carries
  /// it back. Throws [NativeAppleCanceled] when the person closes the sheet.
  Future<NativeAppleCredential> signIn(String nonce);
}

/// Everywhere the sheet does not exist.
class NoNativeAppleSignIn implements NativeAppleSignIn {
  const NoNativeAppleSignIn();

  @override
  Future<bool> available() async => false;

  @override
  Future<NativeAppleCredential> signIn(String nonce) =>
      throw UnsupportedError('Sign in with Apple has no system sheet here');
}

/// iPhone and iPad: the sheet over [nativeAppleChannel].
class ChannelNativeAppleSignIn implements NativeAppleSignIn {
  const ChannelNativeAppleSignIn({this.channel = nativeAppleChannel});

  final MethodChannel channel;

  @override
  Future<bool> available() async {
    try {
      return await channel.invokeMethod<bool>('isAvailable') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<NativeAppleCredential> signIn(String nonce) async {
    final Map<Object?, Object?>? result;
    try {
      result = await channel.invokeMapMethod<Object?, Object?>('signIn', {
        'nonce': nonce,
      });
    } on PlatformException catch (error) {
      if (error.code == 'CANCELED') throw const NativeAppleCanceled();
      rethrow;
    }
    final token = result?['identityToken'];
    final code = result?['authorizationCode'];
    if (token is! String || token.isEmpty || code is! String || code.isEmpty) {
      throw PlatformException(
        code: 'NO_CREDENTIAL',
        message: 'The sheet returned no identity token or code',
      );
    }
    String? name(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    return NativeAppleCredential(
      identityToken: token,
      authorizationCode: code,
      givenName: name(result?['givenName']),
      familyName: name(result?['familyName']),
    );
  }
}

/// The sheet on iOS (iPhone and iPad); nothing elsewhere.
NativeAppleSignIn platformNativeAppleSignIn({TargetPlatform? platform}) =>
    (platform ?? defaultTargetPlatform) == TargetPlatform.iOS && !kIsWeb
    ? const ChannelNativeAppleSignIn()
    : const NoNativeAppleSignIn();
