import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/store/prod_env_policy.dart';

/// A store build carries the backend and the Play project and nothing that
/// brings fakes, sample data or state pictures into the app.
void main() {
  const firebase = <String, Object?>{
    'FIREBASE_API_KEY': 'public-key',
    'FIREBASE_API_KEY_IOS': 'public-ios-key',
    'FIREBASE_PROJECT_ID': 'apparule-prod',
    'FIREBASE_MESSAGING_SENDER_ID': '1234567890',
    'FIREBASE_APP_ID_IOS': '1:1234567890:ios:abc',
    'FIREBASE_APP_ID_ANDROID': '1:1234567890:android:abc',
  };
  const store = <String, Object?>{
    'API_URL': storeApiUrl,
    'APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER': storePlayIntegrityProject,
    ...firebase,
  };

  test('every define the app reads is classified for store builds', () {
    final define = RegExp(
      r"(?:String|bool|int)\.fromEnvironment\(\s*'([A-Za-z0-9_]+)'",
    );
    final read = <String>{};
    var scanned = 0;
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      scanned++;
      for (final match in define.allMatches(file.readAsStringSync())) {
        read.add(match.group(1)!);
      }
    }
    expect(scanned, greaterThan(0), reason: 'no Dart sources were read');
    expect(read, isNotEmpty, reason: 'no define was found');
    expect(
      read.difference(appDefines.keys.toSet()),
      isEmpty,
      reason: 'classify each new define in tool/store/prod_env_policy.dart',
    );
    expect(
      appDefines.keys.toSet().difference(read),
      isEmpty,
      reason: 'drop defines the app no longer reads',
    );
  });

  test('the store env passes', () {
    expect(prodEnvViolations(store), isEmpty);
  });

  test('a server secret in a store build fails the allowlist', () {
    for (final name in [
      'DATABASE_URL',
      'JWT_SECRET',
      'DD_API_KEY',
      'GOOGLE_CLIENT_SECRET',
    ]) {
      final problems = prodEnvViolations({...store, name: 'x'});
      expect(problems, hasLength(1), reason: name);
      expect(problems.single, contains(name));
      expect(problems.single, contains('allowlist'));
    }
  });

  test('the Datadog defines are optional but never empty', () {
    final withRum = {
      ...store,
      'DD_APPLICATION_ID': 'app-id',
      'DD_CLIENT_TOKEN': 'pub-token',
    };
    expect(prodEnvViolations(withRum), isEmpty);
    final problems = prodEnvViolations({...withRum, 'DD_CLIENT_TOKEN': ''});
    expect(problems, hasLength(1));
    expect(problems.single, contains('DD_CLIENT_TOKEN'));
  });

  test('a store build without a Firebase define, or with one empty, fails', () {
    for (final name in firebase.keys) {
      final missing = {...store}..remove(name);
      final absent = prodEnvViolations(missing);
      expect(absent, hasLength(1), reason: name);
      expect(absent.single, contains(name));
      final empty = prodEnvViolations({...store, name: ''});
      expect(empty, hasLength(1), reason: name);
      expect(empty.single, contains(name));
    }
  });

  test('each dev-phone switch fails a store build', () {
    final refused = appDefines.entries
        .where((e) => e.value == StoreDefine.refused)
        .map((e) => e.key)
        .toList();
    expect(refused, isNotEmpty);
    for (final name in refused) {
      final problems = prodEnvViolations({...store, name: 'true'});
      expect(problems, hasLength(1), reason: name);
      expect(problems.single, contains(name));
    }
  });

  test('a missing, wrong or unknown key fails a store build', () {
    expect(prodEnvViolations(const {}), hasLength(2 + firebase.length));
    expect(
      prodEnvViolations({...store, 'API_URL': 'http://apparule.cuesoft.io'}),
      isNotEmpty,
    );
    expect(
      prodEnvViolations(
        {...store, 'API_URL': 'https://apparule.cuesoft.io/api/v1'},
        apiUrl: 'https://apparule.cuesoft.io/api/v1',
      ),
      isNotEmpty,
    );
    expect(
      prodEnvViolations({...store, 'API_URL': 'https://localhost:8080'}),
      isNotEmpty,
    );
    expect(
      prodEnvViolations({
        ...store,
        'APPARULE_PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER': '1',
      }),
      isNotEmpty,
    );
    expect(prodEnvViolations({...store, 'STRIPE_KEY': 'x'}), isNotEmpty);
    expect(prodEnvViolations({...store, 'API_URL': ''}), isNotEmpty);
  });

  test('seed assets are bundled only in the dev flavor', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    final bare = RegExp(r'^\s*-\s*assets/seed/');
    final scoped = RegExp(r'^\s*-\s*path:\s*(assets/seed/\S*)');
    var seeds = 0;
    for (var i = 0; i < lines.length; i++) {
      expect(bare.hasMatch(lines[i]), isFalse, reason: lines[i]);
      final match = scoped.firstMatch(lines[i]);
      if (match == null) continue;
      seeds++;
      final path = match.group(1);
      expect(lines[i + 1].trim(), 'flavors:', reason: '$path has no flavor');
      expect(lines[i + 2].trim(), '- dev', reason: path);
      final after = i + 3 < lines.length ? lines[i + 3].trim() : '';
      expect(
        RegExp(r'^- [a-z]+$').hasMatch(after),
        isFalse,
        reason: '$path ships in a second flavor',
      );
    }
    expect(seeds, greaterThan(0), reason: 'no seed entries were read');
  });
}
