import 'dart:io';

import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/disc_ink.dart';
import '../test/helpers/pump_app.dart';
import '../test/helpers/screen_variants.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('empty state discs on device', (tester) async {
    final out = Directory('/Users/inertia/work/esc');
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
                child: onPlatform(v.platform, EmptyState(kind: kind)),
              ),
            ),
          ),
          themeMode: v.mode,
        );
        await tester.pump(const Duration(milliseconds: 300));
        final ink = await measureDisc(tester, key);
        final tag = '${v.name.replaceAll(' ', '_')}_${kind.name}';
        File('${out.path}/$tag.png').writeAsBytesSync(ink.png);
        debugPrint('ESC $tag $ink');
      }
    }
    debugPrint('ESC DONE');
  });
}
