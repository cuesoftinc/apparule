import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the shipped fonts so text measures like a device, not like Ahem.
Future<void> loadAppFonts() async {
  for (final entry in <String, List<String>>{
    'PhosphorRound': <String>['PhosphorRound'],
    'PhosphorFill': <String>['PhosphorFill'],
    'Space Grotesk': <String>[
      'SpaceGrotesk-Regular',
      'SpaceGrotesk-Medium',
      'SpaceGrotesk-Bold',
    ],
    'Plus Jakarta Sans': <String>[
      'PlusJakartaSans-Regular',
      'PlusJakartaSans-Medium',
      'PlusJakartaSans-SemiBold',
      'PlusJakartaSans-Bold',
    ],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final file in entry.value) {
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(
            File('assets/fonts/$file.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await loader.load();
  }
}
