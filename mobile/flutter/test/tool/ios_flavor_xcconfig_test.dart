import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Each iOS flavor layer says which build configurations include it, and its
/// signing comment never narrows the team to fewer modes than sign with it.
void main() {
  const modes = ['Debug', 'Release', 'Profile'];
  final dir = Directory('ios/Flutter');

  for (final flavor in ['dev', 'prod']) {
    group('$flavor.xcconfig', () {
      final layer = File('${dir.path}/$flavor.xcconfig').readAsStringSync();
      final including = <String>{};
      for (final file in dir.listSync()) {
        if (file is! File || !file.path.endsWith('.xcconfig')) continue;
        if (file.readAsLinesSync().contains('#include "$flavor.xcconfig"')) {
          including.add(file.uri.pathSegments.last.replaceAll('.xcconfig', ''));
        }
      }

      test('the header names every configuration that includes it', () {
        expect(including, isNotEmpty, reason: 'no configuration includes it');
        final header = layer
            .split('\n')
            .takeWhile((l) => l.startsWith('//'))
            .join(' ');
        final named = RegExp(
          '(${modes.join('|')})-$flavor',
        ).allMatches(header).map((m) => m.group(0)!).toSet();
        expect(named, including);
      });

      test('the signing comment names every mode it signs', () {
        final lines = layer.split('\n');
        final team = lines.indexWhere((l) => l.startsWith('DEVELOPMENT_TEAM'));
        expect(team, greaterThan(0), reason: 'no DEVELOPMENT_TEAM line');
        final comment = lines[team - 1];
        expect(comment, startsWith('//'));
        final signed = modes.where((m) => including.contains('$m-$flavor'));
        final named = modes.where(comment.contains).toList();
        if (named.isNotEmpty) {
          expect(
            named,
            containsAll(signed),
            reason: 'the comment names $named, but $signed sign with this team',
          );
        }
      });
    });
  }
}
