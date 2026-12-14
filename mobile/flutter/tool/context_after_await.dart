import 'dart:io';

/// What a scan of `lib` found: the files read and each place a context is
/// used after the widget may be gone, sorted.
typedef ContextReach = ({int scanned, List<String> findings});

/// The calls whose callback runs later, after the frame that scheduled it:
/// by then the widget the context belongs to may be gone.
final RegExp _deferred = RegExp(
  r'(?:\.then|\.whenComplete|\.catchError|(?<!\bref)\.listen'
  r'|\bFuture(?:<[^>]*>)?\.delayed|\bFuture(?:<[^>]*>)?\.microtask'
  r'|\bscheduleMicrotask|\bTimer(?:\.periodic)?|\baddPostFrameCallback)\s*\(',
);

/// A use of a context: a lookup through it (`context.l10n`,
/// `Navigator.of(context)`, `showAppToast(context, …)`), not a check of it.
final RegExp _contextUse = RegExp(
  r'\bcontext\.(?!mounted\b)\w|[(,]\s*context\s*[,)]|\bcontext:\s*context\b',
);

/// A check that the widget is still there.
final RegExp _mountedCheck = RegExp(r'\b(?:context\.)?mounted\b');

/// The lint's own escape hatch.
final RegExp _suppressed = RegExp(
  r'ignore(?:_for_file)?:[^\n]*\buse_build_context_synchronously\b',
);

/// GlobalKeys a provider holds: one set for the app, so every route that
/// builds them shares them.
final RegExp _providerKeys = RegExp(r'\bProvider<[^=;]*\bGlobalKey\b');

/// A callback that takes its own `context` (a builder) brings a live one.
final RegExp _ownContext = RegExp(
  r'\(\s*(?:BuildContext\s+)?context\s*(?:,[^()]*)?\)\s*(?:async\s*)?(?:=>|\{)',
);

/// Scans the Dart sources under [root]/lib.
///
/// `use_build_context_synchronously` (very_good_analysis, fatal in CI)
/// already fails a context used after an `await` in the same function
/// without a `mounted` check. This finds what it does not see:
/// - the lint switched off with an `ignore` comment, and
/// - GlobalKeys held in a provider: two stacked routes that build the same
///   key throw a duplicate-key assertion, and a Scaffold the broken tree
///   leaves registered with its messenger is the likely cause of a toast
///   throwing "Looking up a deactivated widget's ancestor" (N223), and
/// - a context used inside a callback that runs later (`.then`,
///   `.whenComplete`, `.catchError`, `.listen`, `Future.delayed`,
///   `Future.microtask`, `scheduleMicrotask`, `Timer`,
///   `addPostFrameCallback`) with no `mounted` check before the use.
///
/// A callback is the text inside the call's parentheses; a use counts as
/// checked when `mounted` appears before it there. A callback that takes its
/// own `context` parameter is skipped, and so is Riverpod's `ref.listen`,
/// which closes with the widget.
ContextReach scanContextAfterAwait(String root) {
  final findings = <String>[];
  var scanned = 0;
  final lib = Directory('$root/lib');
  if (!lib.existsSync()) return (scanned: 0, findings: findings);
  final files =
      lib
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (file) =>
                file.path.endsWith('.dart') &&
                !file.path.endsWith('.g.dart') &&
                !file.path.endsWith('.freezed.dart') &&
                !file.path.contains('/l10n/generated/'),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    scanned++;
    final path = file.path.substring(root.length + 1);
    final source = file.readAsStringSync();
    for (final match in _suppressed.allMatches(source)) {
      findings.add(
        '$path:${_line(source, match.start)} switches off '
        'use_build_context_synchronously',
      );
    }
    var statementEnd = -1;
    for (final match in _providerKeys.allMatches(source)) {
      // One finding per declaration: its type and its initializer both
      // name the provider.
      if (match.start < statementEnd) continue;
      statementEnd = source.indexOf(';', match.start);
      findings.add(
        '$path:${_line(source, match.start)} holds GlobalKeys in a provider '
        '(one set for every route: scope them to the route)',
      );
    }
    for (final match in _deferred.allMatches(source)) {
      final open = match.end - 1;
      final close = _closing(source, open);
      if (close == null) continue;
      final callback = source.substring(open + 1, close);
      if (_ownContext.matchAsPrefix(callback.trimLeft()) != null) continue;
      final use = _contextUse.firstMatch(_withoutComments(callback));
      if (use == null) continue;
      final before = _withoutComments(callback).substring(0, use.start);
      if (_mountedCheck.hasMatch(before)) continue;
      findings.add(
        '$path:${_line(source, match.start)} uses a context in a '
        'deferred callback with no mounted check',
      );
    }
  }
  return (scanned: scanned, findings: findings);
}

/// The index of the parenthesis closing the one at [open], skipping string
/// literals; null when the source ends first.
int? _closing(String source, int open) {
  var depth = 0;
  String? quote;
  for (var i = open; i < source.length; i++) {
    final char = source[i];
    if (quote != null) {
      if (char == r'\') {
        i++;
      } else if (char == quote) {
        quote = null;
      }
      continue;
    }
    if (char == "'" || char == '"') {
      quote = char;
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}

String _withoutComments(String source) =>
    source.replaceAll(RegExp(r'//[^\n]*'), '');

int _line(String source, int offset) =>
    '\n'.allMatches(source.substring(0, offset)).length + 1;
