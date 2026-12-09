import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Messages and Notifications on the iPad (C84): the list beside the open
/// thread or post on an iPad mini in portrait and in landscape. Both
/// themes.
void main() {
  GoldenTestScenario scenario(String label, Widget screen, Size size) =>
      GoldenTestScenario(
        name: label,
        child: screenFrame(screen, size: size),
      );

  themedGoldenTest(
    'MessagesScreen iPad',
    fileName: 'ipad_messages_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        scenario(
          'iPad portrait',
          const MessagesScreen(),
          const Size(744, 1133),
        ),
        scenario(
          'iPad landscape',
          const MessagesScreen(),
          const Size(1133, 744),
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
        scenario(
          'iPad portrait',
          const NotificationsScreen(),
          const Size(744, 1133),
        ),
        scenario(
          'iPad landscape',
          const NotificationsScreen(),
          const Size(1133, 744),
        ),
      ],
    ),
  );
}
