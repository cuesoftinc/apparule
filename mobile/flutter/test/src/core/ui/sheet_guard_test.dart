import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Owner rule: a tap outside a modal sheet closes it, as do Back, the close
/// button and a swipe down, and none of them drops typed text without
/// asking. `Sheet.show`, `Sheet.showBuilt`, `Sheet.showCard` and
/// `Sheet.showAnchored` (lib/src/core/ui/sheet.dart, routes in
/// sheet_route.dart) are the one way to open one; this scan fails on any
/// other sheet, dialog or popup call in `lib/`, and on any route made
/// undismissable anywhere.

/// The helper itself: the only files that may build sheet routes.
const Set<String> _helper = <String>{
  'lib/src/core/ui/sheet.dart',
  'lib/src/core/ui/sheet_route.dart',
};

final Map<String, RegExp> _rules = <String, RegExp>{
  'sheet or dialog call outside the helper': RegExp(
    r'\b(?:showModalBottomSheet|showBottomSheet|showCupertinoModalPopup|'
    'showCupertinoSheet|showGeneralDialog|showDialog|showAdaptiveDialog|'
    'showCupertinoDialog|showAboutDialog|showMenu|showSearch)'
    r'\s*(?:<[^>]*>)?\s*\(',
  ),
  'sheet or dialog route outside the helper': RegExp(
    r'\b(?:ModalBottomSheetRoute|RawDialogRoute|DialogRoute|'
    'CupertinoDialogRoute|CupertinoModalPopupRoute|CupertinoSheetRoute)'
    r'\s*(?:<[^>]*>)?\s*\(',
  ),
  'sheet route built or extended outside the helper': RegExp(
    r'\b(?:SheetRoute|SheetCardRoute)\s*(?:<[^>]*>)?\s*\(|'
    r'\b(?:extends|with)\s+(?:ModalBottomSheetRoute|RawDialogRoute|'
    r'PopupRoute|SheetDraftGuard)\b',
  ),
  'persistent sheet': RegExp(r'\bDraggableScrollableSheet\s*\('),
  'see-through route': RegExp(r'\bopaque:\s*false\b'),
};

/// Applies to every file, the helper included: no reason allows it.
final RegExp _undismissable = RegExp(
  r'\b(?:isDismissible|barrierDismissible):\s*false\b',
);

/// The exceptions, each with how many lines the rule may match and why.
const Map<String, Map<String, int>> _allowed = <String, Map<String, int>>{
  // The Measure "Your Measurements" peek sheet: in the page, not modal; the
  // page above its peek stays tappable (stop_sheet_test).
  'lib/src/core/ui/stop_sheet.dart': <String, int>{'persistent sheet': 1},
  // The window-wide modal host's own base page, not a sheet.
  'lib/src/core/ui/adaptive/modal_host.dart': <String, int>{
    'see-through route': 1,
  },
  // The phone Message Actions overlay (the lifted bubble): barrier
  // dismissible, and its full-screen backdrop closes it on a tap.
  'lib/src/features/messaging/presentation/message_actions.dart': <String, int>{
    'see-through route': 1,
  },
  // The phone comments sheet's page (go_router): CommentsScreen closes on a
  // tap outside, a drag down and Back, asking first about a typed comment.
  'lib/src/routing/routes.dart': <String, int>{'see-through route': 1},
};

bool _isComment(String line) {
  final t = line.trimLeft();
  return t.startsWith('//') || t.startsWith('*') || t.startsWith('/*');
}

/// The defects of one file, `path:line [rule] text`.
List<String> scan(String path, List<String> lines) {
  final findings = <String>[];
  final counts = <String, List<int>>{};
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_isComment(line)) continue;
    if (_undismissable.hasMatch(line)) {
      findings.add('$path:${i + 1} [undismissable sheet] ${line.trim()}');
    }
    if (_helper.contains(path)) continue;
    for (final entry in _rules.entries) {
      if (entry.value.hasMatch(line)) {
        (counts[entry.key] ??= <int>[]).add(i);
      }
    }
  }
  final allowed = _allowed[path] ?? const <String, int>{};
  for (final entry in counts.entries) {
    final limit = allowed[entry.key] ?? 0;
    if (entry.value.length > limit) {
      for (final i in entry.value) {
        findings.add('$path:${i + 1} [${entry.key}] ${lines[i].trim()}');
      }
    }
  }
  return findings;
}

void main() {
  test('the rules catch every way around the helper', () {
    for (final bad in <String>[
      'showModalBottomSheet<void>(context: context, builder: b);',
      'return showModalBottomSheet(',
      'showCupertinoModalPopup<void>(',
      'final x = await showGeneralDialog<bool>(',
      'showDialog(context: context, builder: b);',
      'showBottomSheet(context: context, builder: b);',
      'navigator.push(ModalBottomSheetRoute<void>(',
      'Navigator.of(context).push(RawDialogRoute<T>(',
      'child: DraggableScrollableSheet(',
      'PageRouteBuilder<void>(opaque: false,',
      'Navigator.of(context).push(SheetRoute<void>(',
      'class _Menu<T> extends PopupRoute<T> {',
      'class _R<T> extends RawDialogRoute<T> with SheetDraftGuard<T> {',
    ]) {
      expect(scan('lib/x.dart', <String>[bad]), isNotEmpty, reason: bad);
    }
    for (final bad in <String>[
      'isDismissible: false,',
      'barrierDismissible: false,',
    ]) {
      expect(scan('lib/x.dart', <String>[bad]), isNotEmpty, reason: bad);
      expect(
        scan('lib/src/core/ui/sheet.dart', <String>[bad]),
        isNotEmpty,
        reason: 'the helper may not either: $bad',
      );
    }
    for (final good in <String>[
      'Sheet.show<void>(context, title: t, child: c);',
      'Sheet.showBuilt<bool>(context, (_) => body);',
      'Sheet.showCard<void>(context, (_) => card);',
      '// showModalBottomSheet would hide the scrim.',
      'barrierDismissible: true,',
      'final showDialogs = true;',
    ]) {
      expect(scan('lib/x.dart', <String>[good]), isEmpty, reason: good);
    }
  });

  test('an allowed file fails on a line beyond its count', () {
    const path = 'lib/src/core/ui/stop_sheet.dart';
    final source = File(path).readAsLinesSync();
    expect(scan(path, source), isEmpty);
    expect(
      scan(path, <String>[...source, 'child: DraggableScrollableSheet(']),
      isNotEmpty,
    );
    expect(
      scan(path, <String>[...source, 'showModalBottomSheet<void>(']),
      isNotEmpty,
    );
  });

  test('every modal sheet in lib/ goes through the Sheet helper', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final findings = <String>[];
    final seen = <String>{};
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      seen.add(path);
      findings.addAll(scan(path, file.readAsLinesSync()));
    }
    // Prints the count so a run that read nothing is visible.
    // ignore: avoid_print
    print('sheet guard: ${files.length} files');
    expect(files.length, greaterThan(100), reason: 'the scan read lib/');
    for (final path in <String>{..._helper, ..._allowed.keys}) {
      expect(seen, contains(path), reason: 'a listed file moved: $path');
    }
    expect(findings, isEmpty, reason: findings.join('\n'));
  });
}
