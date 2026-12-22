import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';

import 'review_flow.dart';

/// The app's side of `test_driver/mobile_journey_driver.dart`. The host polls
/// for step results and screenshot requests; the logs and the artifacts of a
/// public repository get only what passes through here, so no text leaves with
/// the sign-in address or code in it.
class JourneyHost {
  final List<Map<String, String>> _events = <Map<String, String>>[];
  final Completer<bool> _signIn = Completer<bool>();
  final Map<String, String> _verdicts = <String, String>{};
  Map<String, String>? _pending;
  int _shots = 0;
  String _taken = '';

  /// Whether the host holds an address and a code to sign in with.
  Future<bool> get signInConfigured =>
      _signIn.future.timeout(const Duration(seconds: 60));

  void register() {
    developer.registerExtension('ext.journey.start', (method, params) async {
      if (!_signIn.isCompleted) {
        _signIn.complete(params['signIn'] == 'configured');
      }
      return developer.ServiceExtensionResponse.result('{"ok":true}');
    });
    developer.registerExtension('ext.journey.poll', (method, params) async {
      return developer.ServiceExtensionResponse.result(
        jsonEncode(<String, Object?>{
          'events': _events,
          'shot': _pending,
          'verdicts': _verdicts,
        }),
      );
    });
    developer.registerExtension('ext.journey.taken', (method, params) async {
      _taken = params['id'] ?? '';
      return developer.ServiceExtensionResponse.result('{"ok":true}');
    });
  }

  /// One line of the run summary: PASS, FAIL, NOT RUN or NOT TESTED.
  void report(String step, String status, [String detail = '']) {
    _events.add(<String, String>{
      'step': step,
      'status': status,
      'detail': redacted(detail),
    });
  }

  /// Holds the screen still while the host captures it. A screen that shows the
  /// address or the code is never captured, and a capture is thrown away when
  /// the screen came to show one meanwhile. Null once the screenshot is taken,
  /// otherwise why there is none.
  Future<String?> shot(PatrolTester $, String name) async {
    // The system keyboard is outside the widget tree and may suggest what was
    // typed, so it goes before anything is captured.
    FocusManager.instance.primaryFocus?.unfocus();
    final watch = Stopwatch()..start();
    do {
      await $.tester.pump(const Duration(milliseconds: 200));
    } while (watch.elapsed < const Duration(seconds: 1) ||
        ($.tester.view.viewInsets.bottom > 0 &&
            watch.elapsed < const Duration(seconds: 6)));
    if ($.tester.view.viewInsets.bottom > 0) {
      return 'was withheld: the keyboard stayed open';
    }
    if (screenShowsSecret()) return _withheld;
    final id = '${++_shots}';
    _pending = <String, String>{'id': id, 'name': name};
    final wait = Stopwatch()..start();
    while (_taken != id && wait.elapsed < const Duration(seconds: 30)) {
      await $.tester.pump(const Duration(milliseconds: 200));
    }
    _pending = null;
    if (_taken != id) return 'was not taken by the host';
    final secret = screenShowsSecret();
    _verdicts[id] = secret ? 'discard' : 'keep';
    return secret ? _withheld : null;
  }

  static const String _withheld =
      'was withheld: the screen may show the sign-in address or code';
}

/// [text] with the sign-in address and code taken out.
String redacted(String text) {
  var clean = text;
  for (final secret in <String>[reviewEmail.trim(), reviewSignInCode.trim()]) {
    if (secret.isEmpty) continue;
    clean = clean.replaceAll(
      RegExp(RegExp.escape(secret), caseSensitive: false),
      '***',
    );
  }
  return clean;
}

/// Whether the screen may show the sign-in address or code. The code screen
/// and a filled welcome field never count as safe.
bool screenShowsSecret() {
  if (find.byType(EmailCodeScreen).evaluate().isNotEmpty) return true;
  final typedOnWelcome = find.descendant(
    of: find.byType(SignInScreen),
    matching: find.byWidgetPredicate(
      (w) => w is EditableText && w.controller.text.isNotEmpty,
    ),
  );
  if (typedOnWelcome.evaluate().isNotEmpty) return true;
  final email = reviewEmail.trim().toLowerCase();
  final code = reviewSignInCode.trim();
  final texts = <String>[
    for (final e in find.byType(RichText).evaluate())
      (e.widget as RichText).text.toPlainText(),
    for (final e in find.byType(EditableText).evaluate())
      (e.widget as EditableText).controller.text,
  ];
  final codeAlone = RegExp('(?<![0-9])${RegExp.escape(code)}(?![0-9])');
  return texts.any((text) {
    final joined = text.toLowerCase().replaceAll(RegExp(r'[\s\u200B]'), '');
    return (email.isNotEmpty && joined.contains(email)) ||
        (code.isNotEmpty && codeAlone.hasMatch(text));
  });
}
