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
    this.phone = false,
  });

  /// Every method on: the fakes, which can finish any of them.
  static const AuthProviders all = AuthProviders(
    google: true,
    apple: true,
    email: true,
    phone: true,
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

  /// Texted code; on only where the server has an SMS provider.
  final bool phone;

  /// False when the server has no method at all.
  bool get any => google || apple || email || phone;
}

/// The providers the Welcome screen offers; the default is every method (the
/// fakes), and `API_URL` runs swap in [fetchAuthProviders] (di.dart).
@riverpod
FutureOr<AuthProviders> authProviders(Ref ref) => AuthProviders.all;

/// Asks `GET /api/v1/auth/providers` which methods work on this server.
///
/// [hidden] is a comma list (`google,apple`) from the
/// `HIDE_SIGN_IN_PROVIDERS` define, for a stack whose server holds placeholder
/// credentials it cannot tell from real ones; those methods are never shown.
Future<AuthProviders> fetchAuthProviders(Dio dio, {String hidden = ''}) async {
  final off = hidden
      .split(',')
      .map((name) => name.trim().toLowerCase())
      .toSet();
  try {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/auth/providers',
    );
    final data = response.data;
    if (data == null) return AuthProviders.emailOnly;
    return AuthProviders(
      google: data['google'] == true && !off.contains('google'),
      apple: data['apple'] == true && !off.contains('apple'),
      email: data['email'] == true && !off.contains('email'),
      phone: data['phone'] == true && !off.contains('phone'),
    );
  } on DioException {
    return AuthProviders.emailOnly;
  }
}
