import 'dart:io';

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const _lead = Key('lead');
const _trail = Key('trail');

Widget _lead48(Widget button) => KeyedSubtree(key: _lead, child: button);
Widget _trail48(Widget button) => KeyedSubtree(key: _trail, child: button);

void main() {
  const inset = AppLayoutTokens.topBarInset;
  const bar = AppLayoutTokens.topBarHeight;
  const slot = AppLayoutTokens.touchTarget;

  final bars = <String, Widget Function()>{
    'inline': () => AppHeader(
      title: 'Settings',
      platform: AppPlatform.android,
      onBack: () {},
      backLabel: 'Back',
      trailing: _trail48(
        AppIconButton(
          icon: AppIcons.more,
          plain: true,
          size: AppIconButtonSize.l,
          onPressed: () {},
          semanticLabel: 'More',
        ),
      ),
    ),
    'home': () => AppHeader(
      style: AppHeaderStyle.home,
      sideSlot: slot * 2,
      leading: _lead48(
        AppIconButton(
          icon: AppIcons.plus,
          plain: true,
          size: AppIconButtonSize.l,
          onPressed: () {},
          semanticLabel: 'Create',
        ),
      ),
      center: const SizedBox(width: 80, height: 24),
      trailing: _trail48(
        AppIconButton(
          icon: AppIcons.heart,
          plain: true,
          size: AppIconButtonSize.l,
          onPressed: () {},
          semanticLabel: 'Alerts',
        ),
      ),
    ),
    'reels': () => AppHeader(
      style: AppHeaderStyle.reels,
      leading: _lead48(
        AppBackButton(
          onMedia: true,
          platform: AppPlatform.android,
          onPressed: () {},
          semanticLabel: 'Back',
        ),
      ),
      center: const SizedBox(width: 80, height: 24),
    ),
    'story creator close': () => AppHeader(
      style: AppHeaderStyle.onMedia,
      leading: _lead48(
        AppCloseButton(onPressed: () {}, semanticLabel: 'Close'),
      ),
    ),
    'chat': () => AppHeader(
      style: AppHeaderStyle.chat,
      platform: AppPlatform.android,
      onBack: () {},
      backLabel: 'Back',
      center: const SizedBox(width: 80, height: 24),
    ),
  };

  for (final entry in bars.entries) {
    testWidgets('${entry.key}: the leading control sits at one inset, size '
        'and vertical centre', (tester) async {
      await pumpComponent(
        tester,
        SizedBox(width: 390, child: entry.value()),
        size: const Size(390, 800),
        alignment: Alignment.topCenter,
      );
      final finder = entry.key == 'chat' || entry.key == 'inline'
          ? find.byType(AppBackButton)
          : find.byKey(_lead);
      final rect = tester.getRect(finder);
      expect(rect.width, slot, reason: 'size');
      expect(rect.left, closeTo(inset, 0.5), reason: 'inset');
      // Android's inline header carries the Figma 2 px above and below.
      final androidInline = entry.key == 'inline' ? 2.0 : 0.0;
      expect(
        rect.center.dy,
        closeTo(bar / 2 + androidInline, 0.5),
        reason: 'vertical centre',
      );
    });
  }

  testWidgets('the trailing control sits at the same inset and centre', (
    tester,
  ) async {
    for (final name in <String>['inline', 'home']) {
      await pumpComponent(
        tester,
        SizedBox(width: 390, child: bars[name]!()),
        size: const Size(390, 800),
        alignment: Alignment.topCenter,
      );
      final rect = tester.getRect(find.byKey(_trail));
      expect(rect.right, closeTo(390 - inset, 0.5), reason: name);
      expect(
        rect.center.dy,
        closeTo(bar / 2 + (name == 'inline' ? 2 : 0), 0.5),
        reason: name,
      );
    }
  });

  test('no screen builds its own top bar or close control', () {
    final banned = <RegExp>[
      RegExp(r'\bAppTopBar\b'),
      RegExp('_CloseDisc'),
      RegExp(r'MediaActionKind\.close'),
    ];
    final hits = <String>[];
    var read = 0;
    for (final entity in Directory('lib/src').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('core/ui/media_action.dart')) continue;
      read++;
      final text = entity.readAsStringSync();
      for (final token in banned) {
        if (token.hasMatch(text)) hits.add('${entity.path}: ${token.pattern}');
      }
    }
    expect(read, greaterThan(100), reason: 'the scan read nothing');
    expect(hits, isEmpty);
  });
}
