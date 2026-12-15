import 'dart:async';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:integration_test/common.dart';

/// Host side of the App Review recording. Runs the on-device test and hands
/// it two things through service extensions, never printing either:
/// - the review account from `REVIEW_SIGNIN_EMAIL` and `REVIEW_SIGNIN_CODE`
///   in this process's environment (`ext.review.setReviewAccount`, once, at
///   start); with no code the test asks the owner to type it on the phone;
/// - the reserved sign-up address and its fixed code from
///   `REVIEW_SIGNUP_EMAIL` and `REVIEW_SIGNUP_CODE` (`ext.review.setSignUp`,
///   once, at start), when the script found them; the throwaway account is
///   then registered there with no emailed code;
/// - each emailed code for a throwaway account from the file named by
///   `REVIEW_CODE_FILE` (`ext.review.setCode`), deleting the file.
Future<void> main() async {
  final reviewEmail = Platform.environment['REVIEW_SIGNIN_EMAIL'] ?? '';
  final reviewCode = Platform.environment['REVIEW_SIGNIN_CODE'] ?? '';
  final signUpEmail = Platform.environment['REVIEW_SIGNUP_EMAIL'] ?? '';
  final signUpCode = Platform.environment['REVIEW_SIGNUP_CODE'] ?? '';
  final codeFile = File(Platform.environment['REVIEW_CODE_FILE'] ?? '');
  final driver = await FlutterDriver.connect();
  final isolate = driver.appIsolate.id;
  Future<void> handOver(String extension, Map<String, String> args) async {
    for (var i = 0; i < 20; i++) {
      try {
        await driver.serviceClient.callServiceExtension(
          extension,
          isolateId: isolate,
          args: args,
        );
        return;
      } on Object {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  if (reviewEmail.isNotEmpty) {
    await handOver('ext.review.setReviewAccount', <String, String>{
      'email': reviewEmail,
      'code': reviewCode,
    });
  }
  if (signUpEmail.isNotEmpty) {
    await handOver('ext.review.setSignUp', <String, String>{
      'email': signUpEmail,
      'code': signUpCode,
    });
  }
  var done = false;
  final feeder = Timer.periodic(const Duration(milliseconds: 500), (_) async {
    if (done || !codeFile.existsSync()) return;
    final code = codeFile.readAsStringSync().trim();
    if (code.isEmpty) return;
    codeFile.deleteSync();
    await driver.serviceClient.callServiceExtension(
      'ext.review.setCode',
      isolateId: isolate,
      args: <String, String>{'code': code},
    );
  });
  final jsonResult = await driver.requestData(
    null,
    timeout: const Duration(minutes: 35),
  );
  done = true;
  feeder.cancel();
  final response = Response.fromJson(jsonResult);
  await driver.close();
  if (response.allTestsPassed) {
    // ignore: avoid_print, the host script reads this line.
    print('All tests passed.');
    exit(0);
  }
  // ignore: avoid_print, the host script reads this line.
  print('Failure Details:\n${response.formattedFailureDetails}');
  exit(1);
}
