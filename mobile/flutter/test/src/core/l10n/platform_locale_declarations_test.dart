import 'dart:io';

import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// The OS shows its own prompts (iOS permission text, Android's per-app
/// language list) in the languages the app declares, so every language the
/// app has must be declared on both platforms and every iOS permission
/// prompt must be written in each.
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  test('iOS lists every app language in CFBundleLocalizations', () {
    final block = RegExp(
      r'<key>CFBundleLocalizations</key>\s*<array>(.*?)</array>',
      dotAll: true,
    ).firstMatch(plist);
    expect(block, isNotNull, reason: 'Info.plist has no CFBundleLocalizations');
    final declared = RegExp(r'<string>(.*?)</string>')
        .allMatches(block!.group(1)!)
        .map((m) => m.group(1))
        .toList();
    expect(declared, appLanguageCodes);
  });

  test('every iOS permission prompt is written in every language', () {
    final prompts = RegExp(r'<key>(NS\w+UsageDescription)</key>')
        .allMatches(plist)
        .map((m) => m.group(1)!)
        .toList();
    expect(prompts, isNotEmpty);
    final english = File('ios/Runner/en.lproj/InfoPlist.strings')
        .readAsStringSync();
    for (final code in appLanguageCodes) {
      final file = File('ios/Runner/$code.lproj/InfoPlist.strings');
      expect(
        file.existsSync(),
        isTrue,
        reason: '$code has no InfoPlist.strings',
      );
      final strings = file.readAsStringSync();
      for (final key in prompts) {
        final entry = RegExp(
          '^"$key" = "(.+)";\$',
          multiLine: true,
        ).firstMatch(strings);
        expect(entry, isNotNull, reason: '$code lacks $key');
        // A translation is not the English sentence left in place.
        if (code != 'en') {
          final enEntry = RegExp(
            '^"$key" = "(.+)";\$',
            multiLine: true,
          ).firstMatch(english)!.group(1);
          expect(
            entry!.group(1),
            isNot(enEntry),
            reason: '$code $key is English',
          );
        }
      }
    }
  });

  test('the Xcode project ships the strings of every language', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    expect(project, contains('InfoPlist.strings in Resources'));
    for (final code in appLanguageCodes) {
      expect(project, contains('path = $code.lproj/InfoPlist.strings'));
    }
    final regions = RegExp(
      r'knownRegions = \((.*?)\);',
      dotAll: true,
    ).firstMatch(project)!.group(1)!;
    for (final code in appLanguageCodes) {
      expect(
        regions,
        contains(RegExp('\\b$code,')),
        reason: '$code is not a known region',
      );
    }
  });

  test(
    'Android lists every app language and the manifest points at the list',
    () {
      final config = File('android/app/src/main/res/xml/locales_config.xml')
          .readAsStringSync();
      final declared = RegExp(r'<locale android:name="([^"]+)"')
          .allMatches(config)
          .map((m) => m.group(1))
          .toList();
      expect(declared, appLanguageCodes);
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:localeConfig="@xml/locales_config"'));
    },
  );
}
