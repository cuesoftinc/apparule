import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';

/// Test double for the failure paths (flows/auth.md §4): every
/// interactive sign-in throws [exception]; restore reads signed out.
class ThrowingAuthRepository implements AuthRepository {
  ThrowingAuthRepository(this.exception);

  final AuthException exception;

  @override
  Future<AuthSession?> restoreSession() async => null;

  @override
  Future<AuthSession> signInWithGoogle() async => throw exception;

  @override
  Future<AuthSession> signInWithApple() async => throw exception;

  @override
  Future<EmailCodeSent> requestEmailCode(String email) async => throw exception;

  @override
  Future<AuthSession> verifyEmailCode(String email, String code) async =>
      throw exception;

  @override
  Future<EmailCodeSent> requestPhoneCode(String phone) async => throw exception;

  @override
  Future<AuthSession> verifyPhoneCode(String phone, String code) async =>
      throw exception;

  @override
  Future<void> signOut() async {}

  @override
  Stream<AuthSession?> sessionChanges() => const Stream<AuthSession?>.empty();
}
