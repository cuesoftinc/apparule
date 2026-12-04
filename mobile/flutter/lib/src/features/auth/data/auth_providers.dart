import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_providers.g.dart';

/// Which sign-in methods the server has configured; the Welcome screen shows
/// only these, so no button ever leads to an error.
class AuthProviders {
  const AuthProviders({
    required this.google,
    required this.apple,
    required this.email,
  });

  /// Every method on: the fakes, which can finish any of them.
  static const AuthProviders all = AuthProviders(
    google: true,
    apple: true,
    email: true,
  );

  /// When the server cannot be asked: only the emailed code, which reports a
  /// retryable network notice on its own screen.
  static const AuthProviders emailOnly = AuthProviders(
    google: false,
    apple: false,
    email: true,
  );

  final bool google;
  final bool apple;
  final bool email;

  /// False when the server has no method at all.
  bool get any => google || apple || email;
}

/// The providers the Welcome screen offers; the default is every method (the
/// fakes), and `API_URL` runs swap in [fetchAuthProviders] (di.dart).
@riverpod
FutureOr<AuthProviders> authProviders(Ref ref) => AuthProviders.all;

/// Asks `GET /api/v1/auth/providers` which methods work on this server.
Future<AuthProviders> fetchAuthProviders(Dio dio) async {
  try {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/auth/providers',
    );
    final data = response.data;
    if (data == null) return AuthProviders.emailOnly;
    return AuthProviders(
      google: data['google'] == true,
      apple: data['apple'] == true,
      email: data['email'] == true,
    );
  } on DioException {
    return AuthProviders.emailOnly;
  }
}
