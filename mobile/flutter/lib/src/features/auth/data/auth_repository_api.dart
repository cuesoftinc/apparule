import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/native_apple_sign_in.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

/// Opens [url] in the system browser tab and resolves with the app-link
/// the browser lands on; the `flutter_web_auth_2` seam, swapped in tests.
typedef WebAuthenticate =
    Future<String> Function({
      required String url,
      required String callbackUrlScheme,
    });

Future<String> _defaultWebAuthenticate({
  required String url,
  required String callbackUrlScheme,
}) => FlutterWebAuth2.authenticate(
  url: url,
  callbackUrlScheme: callbackUrlScheme,
);

/// The real §9 implementation: the API's Google and Apple SSO handoff, the
/// same method as the web client:
///
///   browser tab on `GET /api/v1/auth/sso/{google|apple}?return_to=apparule://app&cv=`
///   → `apparule://app/auth/callback?handoff=` → `POST /api/v1/auth/sso/exchange`
///   `{handoff, verifier}` → `access_token` → `GET /api/v1/me`
///
/// The PKCE verifier never leaves the app until the exchange. The access
/// token is sent as a Bearer by the shared Dio client (`apiClient`) and
/// rests in [PersistenceService]'s secure storage, never SharedPreferences
/// (CV-2). Silent restore reads that token back through `GET /api/v1/me`;
/// the account it last answered is kept beside the token, so a relaunch
/// opens on that account at once and reads `/me` again behind it (a refused
/// token then signs out, an unreachable API keeps the account).
///
/// The emailed code skips the browser: `POST /api/v1/auth/email/code`
/// `{email, binding, proof}`, then `POST /api/v1/auth/email/verify`
/// `{email, code, binding}` returns the same `access_token`. The binding is a
/// secret this app makes for each address and keeps in memory: the API lets
/// only it try that code, so nobody else can guess the code or use up its
/// attempts. An app that restarts asks for a new code.
///
/// On iPhone and iPad "Continue with Apple" is the system sheet
/// ([NativeAppleSignIn]), not a browser tab: `POST
/// /api/v1/auth/sso/apple/native/start` gives a single-use state and the
/// nonce the sheet signs into its identity token, then `POST
/// /api/v1/auth/sso/apple/native {state, identity_token, authorization_code,
/// given_name, family_name}` returns the same `access_token`. The app never
/// depends on the API shipping first: whenever the native path cannot finish
/// (an API without the route answers `401 unauthenticated`, a server without
/// it configured `503 apple_native_unavailable`, a sheet or code exchange that
/// fails for any other reason) the browser handoff runs instead, with no
/// error shown, as Android and the dev build always do. Only outcomes the
/// browser would end in too are shown: a closed sheet, no network, a rate
/// limit, and a disabled or conflicting account.
///
/// `proof` is the device check ([AppIntegrity]): a Play Integrity token on
/// Android, an App Attest assertion on iPhone, each bound to that binding. A
/// 403 that says the API does not know the iPhone's key (or its challenge
/// went stale) is answered once with a new key.
class AuthRepositoryApi implements AuthRepository {
  AuthRepositoryApi({
    required this._dio,
    required this._persistenceService,
    this._webAuthenticate = _defaultWebAuthenticate,
    this._integrity = const NoAppIntegrity(),
    this._nativeApple = const NoNativeAppleSignIn(),
    this._beforeSignOut,
    Random? random,
  }) : _random = random ?? Random.secure();

  static const String callbackScheme = 'apparule';
  static const String returnTo = 'apparule://app';

  static const String _googleStartPath = '/api/v1/auth/sso/google';
  static const String _appleStartPath = '/api/v1/auth/sso/apple';
  static const String _appleNativeStartPath =
      '/api/v1/auth/sso/apple/native/start';
  static const String _appleNativePath = '/api/v1/auth/sso/apple/native';
  static const String _emailCodePath = '/api/v1/auth/email/code';
  static const String _emailVerifyPath = '/api/v1/auth/email/verify';
  static const String _phoneCodePath = '/api/v1/auth/phone/code';
  static const String _phoneVerifyPath = '/api/v1/auth/phone/verify';
  static const String _exchangePath = '/api/v1/auth/sso/exchange';
  static const String _mePath = '/api/v1/me';
  static const String _logoutPath = '/api/v1/auth/logout';

  // The API's isPKCEVerifier set; 64 characters sits inside its 43 to 128.
  static const String _verifierAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  static const int _verifierLength = 64;
  static const String _keyUnknown = 'key_unknown';
  static const String _challengeExpired = 'challenge_expired';
  // The API's binding: 32 random bytes as unpadded base64url, 43 characters.
  static const int _bindingBytes = 32;

  final Dio _dio;
  final PersistenceService _persistenceService;
  final WebAuthenticate _webAuthenticate;
  final AppIntegrity _integrity;
  final NativeAppleSignIn _nativeApple;
  final Future<void> Function()? _beforeSignOut;
  final Random _random;
  final Map<String, String> _emailBindings = {};
  final StreamController<AuthSession?> _changes =
      StreamController<AuthSession?>.broadcast();

  @override
  Stream<AuthSession?> sessionChanges() => _changes.stream;

  @override
  Future<AuthSession?> restoreSession() async {
    final token = await _persistenceService.readSessionToken();
    if (token == null || token.isEmpty) {
      // Signed out: the sign-in screen is next, so warm the device check.
      unawaited(_integrity.prepare());
      return null;
    }
    // A relaunch opens on the account kept from the last read and checks the
    // token behind it, so the splash never waits on the network (N248).
    final kept = await _readKeptSession(token);
    if (kept != null) {
      unawaited(_checkKeptSession(token, kept));
      return kept;
    }
    try {
      return await _fetchSession();
    } on DioException catch (error) {
      // Restore is best-effort by contract: a gone session means signed
      // out, and an unreachable API leaves the token for the next boot.
      if (error.response?.statusCode == 401) {
        await _persistenceService.clearSessionToken();
      }
      return null;
    }
  }

  /// Reads `/me` again for the kept session: a changed account replaces it,
  /// a refused token signs out, and an unreachable API keeps it. Only while
  /// [token] is still the stored one, so a sign-in or sign-out meanwhile
  /// wins.
  Future<void> _checkKeptSession(String token, AuthSession kept) async {
    Future<bool> current() async =>
        await _persistenceService.readSessionToken() == token;
    try {
      final fresh = await _fetchSession();
      if (fresh != kept && await current()) _changes.add(fresh);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 && await current()) {
        await _persistenceService.clearSessionToken();
        _changes.add(null);
      }
    } on Object {
      // Not an account answer: the kept session stands until the next read.
    }
  }

  /// The account kept for [token]: none when it was kept for another token,
  /// or when the token has expired (a relaunch then reads `/me` first and
  /// goes straight to sign-in, never through the app).
  Future<AuthSession?> _readKeptSession(String token) async {
    try {
      if (_expired(token)) return null;
      final raw = await _persistenceService.readKeptSession();
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      if (json['token'] != _digest(token)) return null;
      final uid = json['uid'];
      if (uid is! String || uid.isEmpty) return null;
      return AuthSession(
        uid: uid,
        email: json['email'] as String?,
        displayName: json['display_name'] as String?,
        photoUrl: json['photo_url'] as String?,
      );
    } on Object {
      return null;
    }
  }

  /// Keeps [session] for the token its `/me` answer was read with, while
  /// that token is still the stored one (a late answer for a token since
  /// signed out or replaced keeps nothing).
  Future<void> _keepSession(AuthSession session, RequestOptions read) async {
    try {
      final sent = read.headers['Authorization'];
      final token = await _persistenceService.readSessionToken();
      if (token == null || sent != 'Bearer $token') return;
      await _persistenceService.writeKeptSession(
        jsonEncode(<String, String?>{
          'token': _digest(token),
          'uid': session.uid,
          'email': session.email,
          'display_name': session.displayName,
          'photo_url': session.photoUrl,
        }),
      );
    } on Object {
      // Kept only to open faster next time; the session already holds.
    }
  }

  static String _digest(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  /// Whether the token's own `exp` (a JWT) has passed or is a minute away;
  /// a token that carries none reads as live, and the server decides.
  static bool _expired(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return false;
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final exp = payload is Map ? payload['exp'] : null;
    if (exp is! num) return false;
    final expiry = DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000);
    return !DateTime.now().isBefore(
      expiry.subtract(const Duration(minutes: 1)),
    );
  }

  @override
  Future<AuthSession> signInWithGoogle() =>
      _signInWithProvider(_googleStartPath);

  @override
  Future<AuthSession> signInWithApple() async {
    if (await _nativeApple.available()) {
      final session = await _tryNativeApple();
      if (session != null) return session;
    }
    return _signInWithProvider(_appleStartPath);
  }

  /// The native sign-in's session, or null when it could not finish and the
  /// browser handoff should run instead. Throws only the outcomes the browser
  /// would end in as well ([_nativeAnswer]).
  Future<AuthSession?> _tryNativeApple() async {
    final String token;
    try {
      final start = await _dio.post<Map<String, dynamic>>(
        _appleNativeStartPath,
      );
      final state = start.data?['state'];
      final nonce = start.data?['nonce'];
      if (state is! String ||
          state.isEmpty ||
          nonce is! String ||
          nonce.isEmpty) {
        return null;
      }
      final NativeAppleCredential credential;
      try {
        credential = await _nativeApple.signIn(nonce);
      } on NativeAppleCanceled {
        throw const AuthException(AuthErrorCode.canceled);
      }
      final finish = await _dio.post<Map<String, dynamic>>(
        _appleNativePath,
        data: {
          'state': state,
          'identity_token': credential.identityToken,
          'authorization_code': credential.authorizationCode,
          if (credential.givenName != null) 'given_name': credential.givenName,
          if (credential.familyName != null)
            'family_name': credential.familyName,
        },
        options: Options(contentType: Headers.jsonContentType),
      );
      final value = finish.data?['access_token'];
      if (value is! String || value.isEmpty) return null;
      token = value;
    } on AuthException {
      rethrow;
    } on DioException catch (error) {
      final answer = _nativeAnswer(error);
      if (answer != null) throw answer;
      return null;
    } on Object {
      // The sheet's own failures (a missing capability is ASAuthorizationError
      // unknown) and anything else the native path throws.
      return null;
    }
    return _adoptToken(token);
  }

  @override
  Future<EmailCodeSent> requestEmailCode(String email) async {
    // A resend keeps the address's binding, so an earlier email still works.
    final binding = _emailBindings[_bindingKey(email)] ??= _newBinding();
    try {
      Response<Map<String, dynamic>> response;
      try {
        response = await _postEmailCode(email, binding);
      } on DioException catch (error) {
        final reason = _proofRetryReason(error);
        if (reason == null) rethrow;
        if (reason == _keyUnknown) await _integrity.forgetKey();
        response = await _postEmailCode(email, binding);
      }
      final data = response.data;
      return EmailCodeSent(
        expiresIn: Duration(seconds: _seconds(data?['expires_in'], 600)),
        resendAfter: Duration(seconds: _seconds(data?['resend_after'], 30)),
      );
    } on DioException catch (error) {
      throw _mapEmailDio(error);
    }
  }

  @override
  Future<EmailCodeSent> requestPhoneCode(String phone) async {
    // A resend keeps the number's binding, so an earlier text still works.
    final binding = _emailBindings[_bindingKey(phone)] ??= _newBinding();
    try {
      final proof = await _integrity.proveCodeRequest(binding);
      final response = await _dio.post<Map<String, dynamic>>(
        _phoneCodePath,
        data: {
          'phone': phone,
          'binding': binding,
          if (proof != null) 'proof': proof.toJson(_integrity.platform),
        },
        options: Options(contentType: Headers.jsonContentType),
      );
      final data = response.data;
      return EmailCodeSent(
        expiresIn: Duration(seconds: _seconds(data?['expires_in'], 600)),
        resendAfter: Duration(seconds: _seconds(data?['resend_after'], 30)),
      );
    } on DioException catch (error) {
      throw _mapEmailDio(error);
    }
  }

  @override
  Future<AuthSession> verifyPhoneCode(String phone, String code) async {
    final binding = _emailBindings[_bindingKey(phone)] ?? '';
    final String token;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _phoneVerifyPath,
        data: {'phone': phone, 'code': code, 'binding': binding},
        options: Options(contentType: Headers.jsonContentType),
      );
      final value = response.data?['access_token'];
      if (value is! String || value.isEmpty) {
        throw const AuthException(
          AuthErrorCode.unknown,
          'Verify returned no access token',
        );
      }
      token = value;
      _emailBindings.remove(_bindingKey(phone));
    } on DioException catch (error) {
      throw _mapEmailDio(error);
    }
    return _adoptToken(token);
  }

  Future<Response<Map<String, dynamic>>> _postEmailCode(
    String email,
    String binding,
  ) async {
    final proof = await _integrity.proveCodeRequest(binding);
    return _dio.post<Map<String, dynamic>>(
      _emailCodePath,
      data: {
        'email': email,
        'binding': binding,
        if (proof != null) 'proof': proof.toJson(_integrity.platform),
      },
      options: Options(contentType: Headers.jsonContentType),
    );
  }

  /// Why the API refused the proof in a way a second try can fix: it does
  /// not know the iPhone's key (a new one is registered), or the challenge it
  /// was made under is gone (a new challenge is fetched). Null otherwise.
  static String? _proofRetryReason(DioException error) {
    if (error.response?.statusCode != 403) return null;
    final detail = _errorBody(error)?['error'];
    if (detail is! Map || detail['code'] != 'human_proof_required') {
      return null;
    }
    final details = detail['details'];
    final reason = details is Map ? details['reason'] : null;
    return reason == _keyUnknown || reason == _challengeExpired
        ? reason as String
        : null;
  }

  static Map<dynamic, dynamic>? _errorBody(DioException error) {
    final data = error.response?.data;
    return data is Map ? data : null;
  }

  @override
  Future<AuthSession> verifyEmailCode(String email, String code) async {
    final String token;
    // With no binding the API answers as for a wrong code, and the person asks
    // again.
    final binding = _emailBindings[_bindingKey(email)] ?? '';
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _emailVerifyPath,
        data: {'email': email, 'code': code, 'binding': binding},
        options: Options(contentType: Headers.jsonContentType),
      );
      final value = response.data?['access_token'];
      if (value is! String || value.isEmpty) {
        throw const AuthException(
          AuthErrorCode.unknown,
          'Verify returned no access token',
        );
      }
      token = value;
      _emailBindings.remove(_bindingKey(email));
    } on DioException catch (error) {
      throw _mapEmailDio(error);
    }
    return _adoptToken(token);
  }

  Future<AuthSession> _signInWithProvider(String startPath) async {
    final verifier = _newVerifier();
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final callback = await _authenticate(startPath, challenge);
    final handoff = _handoffOf(callback);
    return _adoptToken(await _exchange(handoff, verifier));
  }

  /// Keeps [token], reads the account it opens, and announces the session.
  Future<AuthSession> _adoptToken(String token) async {
    await _persistenceService.writeSessionToken(token);
    final AuthSession session;
    try {
      session = await _fetchSession();
    } on DioException catch (error) {
      await _persistenceService.clearSessionToken();
      throw _mapDio(error);
    }
    _changes.add(session);
    return session;
  }

  @override
  Future<void> signOut() async {
    try {
      try {
        // While the session still speaks for the account (this phone's push
        // token goes first).
        await _beforeSignOut?.call();
      } on Object {
        // Sign-out never waits on it.
      }
      try {
        await _dio.post<void>(_logoutPath);
      } on Object {
        // Local sign-out never depends on the network; the token below is
        // the credential and it is purged regardless.
      }
    } finally {
      await _persistenceService.clearSessionToken();
      _changes.add(null);
    }
  }

  Future<String> _authenticate(String startPath, String challenge) async {
    final start = Uri.parse(
      '${_dio.options.baseUrl.replaceFirst(RegExp(r'/+$'), '')}$startPath',
    ).replace(queryParameters: {'return_to': returnTo, 'cv': challenge});
    try {
      return await _webAuthenticate(
        url: start.toString(),
        callbackUrlScheme: callbackScheme,
      );
    } on PlatformException catch (error) {
      // flutter_web_auth_2 reports a dismissed tab as CANCELED.
      throw AuthException(
        error.code == 'CANCELED'
            ? AuthErrorCode.canceled
            : AuthErrorCode.unknown,
        error.message,
      );
    }
  }

  String _handoffOf(String callback) {
    final query = Uri.parse(callback).queryParameters;
    final error = query['error'];
    if (error != null) {
      throw AuthException(
        _redirectErrorCode(error),
        query['error_description'] ?? query['message'] ?? error,
      );
    }
    final handoff = query['handoff'];
    if (handoff == null || handoff.isEmpty) {
      throw const AuthException(
        AuthErrorCode.unknown,
        'Sign-in returned no handoff',
      );
    }
    return handoff;
  }

  Future<String> _exchange(String handoff, String verifier) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        _exchangePath,
        data: {'handoff': handoff, 'verifier': verifier},
        options: Options(contentType: Headers.jsonContentType),
      );
      final token = response.data?['access_token'];
      if (token is! String || token.isEmpty) {
        throw const AuthException(
          AuthErrorCode.unknown,
          'Exchange returned no access token',
        );
      }
      return token;
    } on DioException catch (error) {
      throw _mapDio(error);
    }
  }

  Future<AuthSession> _fetchSession() async {
    final response = await _dio.get<Map<String, dynamic>>(_mePath);
    final data = response.data;
    final id = data?['id'];
    if (data == null || id is! String) {
      throw const AuthException(
        AuthErrorCode.unknown,
        'Session read returned no account',
      );
    }
    final session = AuthSession(
      uid: id,
      email: data['email'] as String?,
      displayName: data['display_name'] as String?,
      photoUrl: data['avatar_url'] as String?,
    );
    await _keepSession(session, response.requestOptions);
    return session;
  }

  static AuthErrorCode _redirectErrorCode(String error) => switch (error) {
    'access_denied' => AuthErrorCode.canceled,
    'account_disabled' => AuthErrorCode.userDisabled,
    'account_conflict' => AuthErrorCode.accountConflict,
    _ => AuthErrorCode.unknown,
  };

  static int _seconds(Object? value, int fallback) =>
      value is int && value > 0 ? value : fallback;

  String _bindingKey(String email) => email.trim().toLowerCase();

  String _newBinding() => base64Url
      .encode(List<int>.generate(_bindingBytes, (_) => _random.nextInt(256)))
      .replaceAll('=', '');

  String _newVerifier() => String.fromCharCodes(
    List<int>.generate(
      _verifierLength,
      (_) => _verifierAlphabet.codeUnitAt(
        _random.nextInt(_verifierAlphabet.length),
      ),
    ),
  );

  /// flows/auth.md §4: connectivity failures surface as the offline
  /// notice; everything else is a retryable unknown carrying the API's
  /// error code for logs.
  static AuthException _mapDio(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return AuthException(AuthErrorCode.network, error.message);
      case DioExceptionType.badCertificate:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return AuthException(AuthErrorCode.unknown, _apiMessage(error));
    }
  }

  /// The emailed-code endpoints answer refusals with their own statuses; the
  /// handoff exchange's statuses mean something else, so it uses [_mapDio].
  static AuthException _mapEmailDio(DioException error) {
    if (error.type == DioExceptionType.badResponse) {
      final status = error.response?.statusCode;
      final data = error.response?.data;
      final detail = data is Map ? data['error'] : null;
      final code = detail is Map ? detail['code'] : null;
      final mapped = switch ((status, code)) {
        (403, 'human_proof_required') => AuthErrorCode.proofRequired,
        (503, 'human_proof_unavailable') => AuthErrorCode.proofUnavailable,
        (429, _) => AuthErrorCode.rateLimited,
        (400 || 422, _) => AuthErrorCode.invalidEmail,
        (401, _) => AuthErrorCode.codeInvalid,
        (403, 'account_disabled') => AuthErrorCode.userDisabled,
        _ => null,
      };
      if (mapped != null) return AuthException(mapped, _apiMessage(error));
    }
    return _mapDio(error);
  }

  /// What the native endpoints answered that the browser flow would answer
  /// too, so it is shown instead of a second sign-in: no network, a rate
  /// limit (both starts share one meter), and the server's decision about
  /// the account. Null for everything else, which the browser handoff retries.
  static AuthException? _nativeAnswer(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
        return AuthException(AuthErrorCode.network, error.message);
      case DioExceptionType.badResponse:
        final detail = _errorBody(error)?['error'];
        final code = detail is Map ? detail['code'] : null;
        final mapped = switch ((error.response?.statusCode, code)) {
          (403, 'account_disabled') => AuthErrorCode.userDisabled,
          (409, 'account_conflict') => AuthErrorCode.accountConflict,
          (429, _) => AuthErrorCode.rateLimited,
          _ => null,
        };
        return mapped == null
            ? null
            : AuthException(mapped, _apiMessage(error));
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.badCertificate:
      case DioExceptionType.transformTimeout:
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return null;
    }
  }

  static String? _apiMessage(DioException error) {
    final data = error.response?.data;
    final detail = data is Map ? data['error'] : null;
    if (detail is Map && detail['code'] is String) {
      return '${error.response?.statusCode} ${detail['code']}';
    }
    return error.message;
  }
}
