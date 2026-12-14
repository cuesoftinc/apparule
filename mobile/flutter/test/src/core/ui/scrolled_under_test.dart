import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/scrolled_under.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const Key _list = ValueKey('list');

Future<void> _pump(WidgetTester tester, TargetPlatform platform) async {
  tester.view
    ..physicalSize = const Size(402, 874)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light().copyWith(platform: platform),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AppScreen(
        heading: 'Settings',
        onBack: () {},
        backLabel: 'Back',
        surface: true,
        body: Builder(
          builder: (context) => ListView.builder(
            key: _list,
            padding: appScrollPadding(context, EdgeInsets.zero),
            itemCount: 40,
            itemBuilder: (context, i) =>
                SizedBox(height: 64, child: Text('row $i')),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ScrolledUnderSurfaceState _surface(WidgetTester tester) =>
    tester.state<ScrolledUnderSurfaceState>(
      find.descendant(
        of: find.byType(AppHeader),
        matching: find.byType(ScrolledUnderSurface),
      ),
    );

double _opacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.byKey(const ValueKey<String>('scrolled-under-surface')),
    )
    .opacity;

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets(
      'a header takes a surface once the page scrolls under it '
      '(${platform.name})',
      (tester) async {
        await _pump(tester, platform);
        expect(_surface(tester).scrolledUnder, isFalse);
        expect(_opacity(tester), 0);

        // Down a little, then up a little: the header floats back over rows.
        await tester.drag(find.byKey(_list), const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.drag(find.byKey(_list), const Offset(0, 120));
        await tester.pumpAndSettle();
        expect(_surface(tester).scrolledUnder, isTrue);
        expect(_opacity(tester), 1);
        // The surface's own blur, not the glass back button's.
        final blur = find.descendant(
          of: find.byKey(const ValueKey<String>('scrolled-under-surface')),
          matching: find.byType(BackdropFilter),
        );
        if (platform == TargetPlatform.iOS) {
          expect(blur, findsOneWidget);
          expect(
            tester.widget<BackdropFilter>(blur).filter,
            isA<ImageFilter>(),
          );
        } else {
          expect(blur, findsNothing);
        }

        // Back at the top it sits on the page again.
        await tester.fling(find.byKey(_list), const Offset(0, 3000), 4000);
        await tester.pumpAndSettle();
        expect(_surface(tester).scrolledUnder, isFalse);
        expect(_opacity(tester), 0);
      },
    );
  }

  testWidgets('a header over media never takes a surface', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: AppHeader(
            style: AppHeaderStyle.onMedia,
            center: Text('Story'),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('scrolled-under-surface')),
      findsNothing,
    );
  });
}
