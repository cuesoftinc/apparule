import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/adaptive_golden.dart';
import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Messages and Notifications on the iPad (C84): the list beside the open
/// thread or post on an iPad mini in portrait and in landscape. Both
/// themes.
void main() {
  GoldenTestScenario scenario(
    String label,
    Widget screen,
    Size size, {
    String path = '/messages',
  }) => GoldenTestScenario(
    name: label,
    child: screenFrame(screen, size: size, path: path),
  );

  themedGoldenTest(
    'MessagesScreen iPad',
    fileName: 'ipad_messages_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        ...adaptiveScenarios(
          (label, size) => scenario(label, const MessagesScreen(), size),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'NotificationsScreen iPad',
    fileName: 'ipad_notifications_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        ...adaptiveScenarios(
          (label, size) => scenario(
            label,
            const NotificationsScreen(),
            size,
            path: '/notifications',
          ),
        ),
      ],
    ),
  );
}
