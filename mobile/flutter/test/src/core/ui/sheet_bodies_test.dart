import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/messaging/presentation/message_actions.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart';

/// The sheets that draw their own body (`Sheet.showBuilt`) close on a tap
/// above them on a phone, as `Sheet.show` sheets do (sheet_test).
void main() {
  final bodies = <String, Future<Object?> Function(BuildContext context)>{
    'message actions': (context) => showMessageActions<int>(
      context,
      title: 'More',
      actions: const <MessageActionItem<int>>[
        MessageActionItem(icon: AppIcons.close, label: 'Mute', value: 1),
      ],
    ),
    'select with search': (context) => showAppSelectSheet<int>(
      context,
      title: 'Country',
      options: <AppSelectOption<int>>[
        for (var i = 0; i < 20; i++)
          AppSelectOption<int>(value: i, label: 'Option $i'),
      ],
    ),
    'reel comments': (context) => showReelCommentsSheet(
      context,
      reelId: 'reel-1',
      now: DateTime(2026, 12, 13),
    ),
    'look sheet': (context) =>
        showLookSheet(context, postId: 'post-adaora-ivory-mermaid'),
  };

  for (final MapEntry(key: name, value: open) in bodies.entries) {
    testWidgets('$name closes on a tap above it', (tester) async {
      useWindow(tester, const Size(390, 844));
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => open(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);

      await tester.tapAt(const Offset(40, 60));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(sheet, findsNothing);
    });
  }
}
