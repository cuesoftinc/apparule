import 'dart:async';

import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:flutter/services.dart';

/// Set with `--dart-define=APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER`;
/// empty sends NOT_CONFIGURED instead of a token.
const String playIntegrityCloudProjectNumberDefine = String.fromEnvironment(
  'APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER',
);

/// MainActivity answers this channel with Play Integrity's standard API.
const MethodChannel playIntegrityChannel = MethodChannel(
  'io.cuesoft.apparule/play_integrity',
);

const Duration playIntegrityTimeout = Duration(seconds: 4);

/// Android: a standard Play Integrity token bound to the code request.
class PlayIntegrity implements AppIntegrity {
  const PlayIntegrity({
    this.cloudProjectNumber = playIntegrityCloudProjectNumberDefine,
    this.channel = playIntegrityChannel,
    this.timeout = playIntegrityTimeout,
  });

  final String cloudProjectNumber;
  final MethodChannel channel;
  final Duration timeout;

  @override
  String get platform => 'android';

  int? get _projectNumber {
    final number = int.tryParse(cloudProjectNumber.trim());
    return number != null && number > 0 ? number : null;
  }

  @override
  Future<void> prepare() async {
    final project = _projectNumber;
    if (project == null) return;
    try {
      await channel.invokeMethod<void>('prepare', {
        'cloudProjectNumber': project,
      });
    } on Exception {
      // A failed warm-up surfaces as the error name on the next proof.
    }
  }

  @override
  Future<IntegrityProof> proveCodeRequest(String binding) async {
    final project = _projectNumber;
    if (project == null) return IntegrityError(integrityNotConfigured);
    try {
      final token = await channel
          .invokeMethod<Object?>('request', {
            'cloudProjectNumber': project,
            'requestHash': integrityRequestHash(emailCodeProofPurpose, binding),
          })
          .timeout(timeout);
      if (token is! String || token.isEmpty) return IntegrityError('NO_TOKEN');
      return IntegrityToken(token);
    } on TimeoutException {
      return IntegrityError(integrityTimeout);
    } on PlatformException catch (error) {
      return IntegrityError(error.code);
    } on MissingPluginException {
      return IntegrityError('CHANNEL_UNAVAILABLE');
    } on Exception {
      return IntegrityError('CLIENT_ERROR');
    }
  }

  @override
  Future<void> forgetKey() async {}
}
