import 'package:apparule/src/features/auth/data/app_integrity.dart';

/// Answers in memory with no platform channel, for the dev build and tests
/// (the mobile analogue of web's TEST_MODE: no check runs).
class FakeAppIntegrity implements AppIntegrity {
  FakeAppIntegrity({
    this.platform = 'android',
    this.proof = const IntegrityToken('fake-integrity-token'),
  });

  @override
  final String platform;

  /// What proveCodeRequest answers; null sends no proof.
  IntegrityProof? proof;

  /// The next proof is this error name once, instead of [proof].
  String? failNext;

  int _prepares = 0;
  int _forgets = 0;
  final List<String> _bindings = [];

  int get prepares => _prepares;

  int get forgets => _forgets;

  List<String> get bindings => List.unmodifiable(_bindings);

  @override
  Future<void> prepare() async => _prepares++;

  @override
  Future<IntegrityProof?> proveCodeRequest(String binding) async {
    _bindings.add(binding);
    final error = failNext;
    if (error == null) return proof;
    failNext = null;
    return IntegrityError(error);
  }

  @override
  Future<void> forgetKey() async => _forgets++;
}
