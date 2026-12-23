import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:integration_test/common.dart';
import 'package:vm_service/vm_service.dart' as vms;
import 'package:vm_service/vm_service_io.dart';

/// Host side of `integration_test/mobile_journey_test.dart`, run by
/// `tool/mobile_journey.sh`. It hands the app the sign-in address and code from
/// `REVIEW_SIGNIN_EMAIL` and `REVIEW_SIGNIN_CODE`, captures the screen when
/// the app asks, and writes `journey.md` and the screenshots to `JOURNEY_OUT`.
/// Neither is ever printed or written. `flutter drive` forwards the app's own
/// output, which may carry a widget dump, so the script keeps this process's
/// log off the public job log.
Future<void> main() async {
  final environment = Platform.environment;
  final email = environment['REVIEW_SIGNIN_EMAIL'] ?? '';
  final code = environment['REVIEW_SIGNIN_CODE'] ?? '';
  final ios = environment['JOURNEY_PLATFORM'] == 'ios';
  final out = Directory(environment['JOURNEY_OUT'] ?? 'build/journey');
  final private = Directory(environment['JOURNEY_PRIVATE'] ?? 'build/private');
  final shots = Directory('${out.path}/screenshots')
    ..createSync(recursive: true);
  private.createSync(recursive: true);

  // Stage and step names only: the script shows this file on the public log.
  void progress(String line) => File(
    '${private.path}/progress',
  ).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

  final phone = ios ? 'iOS simulator' : 'Android emulator';
  var events = <Map<String, dynamic>>[];
  var retried = '';
  void summarise([String note = '']) {
    String cell(Object? value) => '$value'.replaceAll('|', '/');
    File('${out.path}/journey.md').writeAsStringSync(
      <String>[
        '### Mobile journey, $phone',
        '',
        if (headline(events) case final String line) ...<String>[line, ''],
        '| Step | Result | Detail |',
        '| --- | --- | --- |',
        for (final event in events)
          '| ${<String>['step', 'status', 'detail'].map((key) {
            return cell(event[key]);
          }).join(' | ')} |',
        '',
        note,
        if (retried.isNotEmpty) retried,
        '',
      ].join('\n'),
    );
  }

  summarise('The app did not report a result.');
  progress('driver started, connecting to the app');
  // Never the first isolate listed: a slow emulator can have replaced it.
  Future<FlutterDriver> connect() async =>
      FlutterDriver.connect(isolateNumber: await appIsolateNumber());
  FlutterDriver driver;
  try {
    driver = await connect();
  } on Object catch (error) {
    // A run that needed this does not count as a clean one. Type only: the log is public.
    retried = 'Connect retried once after ${error.runtimeType}.';
    progress(retried);
    await Future<void>.delayed(const Duration(seconds: 5));
    driver = await connect();
  }
  final isolate = driver.appIsolate.id!;
  progress('connected to the app');

  Future<Map<String, dynamic>> call(
    String extension, [
    Map<String, String> args = const <String, String>{},
  ]) async {
    final response = await driver.serviceClient
        .callServiceExtension(extension, isolateId: isolate, args: args)
        .timeout(const Duration(seconds: 20));
    return response.json ?? <String, dynamic>{};
  }

  Future<void> handOver(String extension, Map<String, String> args) async {
    for (var i = 0; i < 40; i++) {
      try {
        await call(extension, args);
        return;
      } on Object {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    summarise('The app never took the hand-over from the host.');
    exit(1);
  }

  final configured = email.isNotEmpty && code.isNotEmpty;
  if (configured) {
    // From here the app's output may hold the address: the script reads this
    // file to decide whether any of the log may be shown.
    File('${private.path}/handed-over').writeAsStringSync('');
    await handOver('ext.review.setReviewAccount', <String, String>{
      'email': email,
      'code': code,
    });
  }
  await handOver('ext.journey.start', <String, String>{
    'signIn': configured ? 'configured' : 'missing',
  });

  progress('the app took the hand-over, journey running');
  var shown = 0;

  final held = <String, String>{}; // shot id to name, until the app's verdict
  Future<void> capture(String path) async {
    final result = ios
        ? await Process.run('xcrun', <String>[
            'simctl',
            'io',
            'booted',
            'screenshot',
            path,
          ])
        : await Process.run('adb', <String>[
            'exec-out',
            'screencap',
            '-p',
          ], stdoutEncoding: null);
    if (result.exitCode != 0) throw StateError('screenshot failed');
    if (!ios) File(path).writeAsBytesSync(result.stdout as List<int>);
  }

  Future<void> poll() async {
    final state = await call('ext.journey.poll');
    events = (state['events'] as List<dynamic>).cast<Map<String, dynamic>>();
    summarise();
    for (; shown < events.length; shown++) {
      progress('${events[shown]['step']}: ${events[shown]['status']}');
    }
    final verdicts = state['verdicts'] as Map<String, dynamic>;
    for (final id in held.keys.toList()) {
      final verdict = verdicts[id];
      if (verdict == null) continue;
      final file = File('${private.path}/$id.png');
      if (verdict == 'keep') file.copySync('${shots.path}/${held[id]}.png');
      file.deleteSync();
      held.remove(id);
    }
    final shot = state['shot'] as Map<String, dynamic>?;
    if (shot == null) return;
    final id = shot['id'] as String;
    if (held.containsKey(id)) return;
    await capture('${private.path}/$id.png');
    held[id] = shot['name'] as String;
    await call('ext.journey.taken', <String, String>{'id': id});
  }

  var done = false;
  String? result;
  unawaited(
    driver
        .requestData(null, timeout: const Duration(minutes: 42))
        .then<void>((value) => result = value)
        .catchError((Object _) {})
        .whenComplete(() => done = true),
  );
  var missed = 0;
  while (!done && missed < 30) {
    try {
      await poll();
      missed = 0;
    } on Object {
      missed++;
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  try {
    await poll();
  } on Object {
    // The app has gone; the last poll's results stand.
  }

  final jsonResult = result;
  if (jsonResult == null) {
    summarise('The app stopped answering before the journey finished.');
    exit(1);
  }
  final response = Response.fromJson(jsonResult);
  final failed = events.any((event) => event['status'] == 'FAIL');
  var note = '';
  if (!response.allTestsPassed && !failed) {
    // Only the type names: the details can hold what was typed.
    final types = RegExp(r'\b[A-Za-z]+(?:Exception|Error|Failure)\b')
        .allMatches(response.formattedFailureDetails)
        .map((match) => match.group(0))
        .toSet();
    note =
        'The app raised errors outside the steps: '
        '${types.isEmpty ? 'no type named' : types.join(', ')}.';
  }
  // A screenshot taken but never ruled on was not saved.
  if (held.isNotEmpty) note = '$note A screenshot was not saved.'.trim();
  summarise(note);
  final passed = response.allTestsPassed && !failed && held.isEmpty;
  stdout.writeln(jsonEncode(<String, bool>{'passed': passed}));
  await driver.close();
  exit(passed ? 0 : 1);
}

/// The app's root isolate: named main and serving the driver extension, newest first.
Future<int> appIsolateNumber() async {
  final http = Uri.parse(Platform.environment['VM_SERVICE_URL']!);
  final path = http.path.endsWith('/') ? http.path : '${http.path}/';
  final service = await vmServiceConnectUri(
    http.replace(scheme: 'ws', path: '${path}ws').toString(),
  );
  try {
    for (var i = 0; i < 120; i++) {
      final vm = await service.getVM();
      for (final ref in vm.isolates!.reversed.where((r) => r.name == 'main')) {
        try {
          final isolate = await service.getIsolate(ref.id!);
          final extensions = isolate.extensionRPCs ?? const <String>[];
          if (extensions.contains('ext.flutter.driver')) {
            return int.parse(ref.number!);
          }
        } on vms.SentinelException {
          // Collected while we looked: the next pass finds its successor.
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  } finally {
    await service.dispose();
  }
  throw StateError('no main isolate served the driver extension within 60 s');
}

/// The report's first line when steps did not run, so a run that stopped early
/// cannot be read as a pass or as an unexplained failure.
String? headline(List<Map<String, dynamic>> events) {
  final skipped = <Object?>[
    for (final event in events)
      if (event['status'] == 'NOT RUN') event['step'],
  ];
  final failed = events.where((event) => event['status'] == 'FAIL').firstOrNull;
  if (failed == null || skipped.isEmpty) return null;
  final why = '${failed['detail']}'.startsWith('sign-in is not configured')
      ? 'Sign-in is not configured on this run'
      : 'The journey failed at "${failed['step']}"';
  return '**$why. These steps did NOT run: ${skipped.join(', ')}.**';
}
