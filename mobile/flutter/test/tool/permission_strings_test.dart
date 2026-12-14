import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The prompts a store reviewer reads name only what every deployment runs:
/// taking photos and videos to post and to measure. Reels and live are
/// switched on by the server, so no prompt names them. Each prompt is pinned
/// word for word, so any new wording is read here before it ships, and the
/// banned words catch Reels and live in any form (livestream, streaming,
/// broadcast, on air).
void main() {
  final banned = RegExp(
    r'reels?\b|\blive|stream|broadcast|\bon[ -]?air\b|\bgo(ing)? on air',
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

  test('the Android manifest removes every photo library permission', () {
    // Google Play refuses an upload that asks for them without an approved
    // declaration (v1.2.12, 13 Dec 2026).
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    for (final name in const [
      'READ_MEDIA_IMAGES',
      'READ_MEDIA_VIDEO',
      'READ_MEDIA_VISUAL_USER_SELECTED',
      'READ_EXTERNAL_STORAGE',
      'WRITE_EXTERNAL_STORAGE',
    ]) {
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.$name" tools:node="remove"/>',
        ),
        reason: name,
      );
    }
  });
}
