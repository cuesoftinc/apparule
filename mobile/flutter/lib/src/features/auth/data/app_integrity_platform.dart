import 'package:apparule/src/features/auth/data/app_attest.dart';
import 'package:apparule/src/features/auth/data/app_integrity.dart';
import 'package:apparule/src/features/auth/data/play_integrity.dart';
import 'package:apparule/src/features/auth/data/proof_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// The device check this platform runs: Play Integrity on Android, App
/// Attest on iPhone, none elsewhere (the API decides what a request with no
/// proof gets).
AppIntegrity platformAppIntegrity(Dio dio, {TargetPlatform? platform}) =>
    switch (platform ?? defaultTargetPlatform) {
      TargetPlatform.android => const PlayIntegrity(),
      TargetPlatform.iOS => AppAttest(api: ProofApiDio(dio)),
      _ => const NoAppIntegrity(),
    };
