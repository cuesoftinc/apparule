import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The prompts a store reviewer reads name only what every deployment runs:
/// taking photos and videos to post and to measure. Reels and live are
/// switched on by the server, so no prompt names them.
void main() {
  final banned = RegExp(
    r'\breels?\b|\blive\b|\bbroadcast',
    caseSensitive: false,
  );

  Map<String, String> usageStrings() {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final entry = RegExp(
      r'<key>(NS\w+UsageDescription)</key>\s*<string>([^<]*)</string>',
    );
    return <String, String>{
      for (final m in entry.allMatches(plist)) m.group(1)!: m.group(2)!,
    };
  }

  test('no iOS permission prompt names Reels or going live', () {
    final strings = usageStrings();
    expect(
      strings.keys,
      containsAll(<String>[
        'NSCameraUsageDescription',
        'NSMicrophoneUsageDescription',
        'NSPhotoLibraryUsageDescription',
      ]),
    );
    final named = <String>[
      for (final MapEntry(:key, :value) in strings.entries)
        if (banned.hasMatch(value)) '$key: $value',
    ];
    expect(named, isEmpty, reason: named.join('\n'));
  });

  test('each prompt says what it is for', () {
    final strings = usageStrings();
    expect(strings['NSCameraUsageDescription'], contains('measurements'));
    expect(strings['NSCameraUsageDescription'], contains('post'));
    expect(strings['NSMicrophoneUsageDescription'], contains('video'));
    expect(strings['NSPhotoLibraryUsageDescription'], contains('post'));
  });

  test('the Android manifest gives no Reels or live reason', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final comments = RegExp(
      '<!--(.*?)-->',
      dotAll: true,
    ).allMatches(manifest).map((m) => m.group(1)!).toList();
    expect(comments, isNotEmpty);
    final named = comments.where(banned.hasMatch).toList();
    expect(named, isEmpty, reason: named.join('\n'));
  });
}
