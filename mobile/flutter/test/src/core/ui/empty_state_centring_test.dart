import 'dart:io';

import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/disc_ink.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/screen_variants.dart';

Future<void> _loadFont(String family) async {
  final loader = FontLoader(family)
    ..addFont(
      Future<ByteData>.value(
        ByteData.sublistView(
          File('assets/fonts/$family.ttf').readAsBytesSync(),
        ),
      ),
    );
  await loader.load();
}

void main() {
  testWidgets('every EmptyState glyph sits within 0.5 pt of its disc centre', (
    tester,
  ) async {
    await _loadFont('PhosphorRound');
    await _loadFont('PhosphorFill');
    final off = <String>[];
    var measured = 0;
    for (final v in screenVariants) {
      for (final kind in EmptyStateKind.values) {
        final key = GlobalKey();
        await tester.pumpApp(
          Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 393,
                child: onPlatform(
                  v.platform,
                  EmptyState(kind: kind, owner: EmptyStateOwner.self),
                ),
              ),
            ),
          ),
          themeMode: v.mode,
        );
        final ink = await measureDisc(tester, key);
        measured++;
        if (!ink.centred) {
          off.add('${v.name} ${kind.name} $ink');
        }
      }
    }
    expect(measured, EmptyStateKind.values.length * screenVariants.length);
    expect(off, isEmpty);
  });
}
