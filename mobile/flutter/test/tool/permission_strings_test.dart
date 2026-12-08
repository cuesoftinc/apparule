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

  const approved = <String, String>{
    'NSCameraUsageDescription':
        'Apparule uses the camera to take the full-body photos that become '
        'your measurements, and the photos and videos you choose to post. '
        'Measurement photos stay private and are deleted after 30 days; '
        'measurements are shared only inside an order you place.',
    'NSMicrophoneUsageDescription':
        'Apparule uses the microphone to record sound with the videos you '
        'take to post. Sound is recorded only while you are recording a '
        'video.',
    'NSPhotoLibraryUsageDescription':
        'Apparule opens your photo library so you can pick photos and videos '
        'to post. Only the items you select are attached.',
    'NSLocalNetworkUsageDescription':
        'Apparule connects to the development server on your local network '
        'to load your account and looks.',
  };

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

  test('each prompt is the approved wording, word for word', () {
    expect(usageStrings(), approved);
  });

  test('the banned words catch every way of naming Reels or live', () {
    for (final phrase in <String>[
      'to record Reels',
      'a reel',
      'when you go live',
      'when you livestream to followers',
      'and to stream',
      'while streaming',
      'Live Now',
      'to broadcast',
      'while you are on air',
    ]) {
      expect(banned.hasMatch(phrase), isTrue, reason: phrase);
    }
    for (final string in approved.values) {
      expect(banned.hasMatch(string), isFalse, reason: string);
    }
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
