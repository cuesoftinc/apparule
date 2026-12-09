import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';

/// UserRow (Figma §8.2b social rows) — trailing follow/following/none ×
/// avatar 32/44, both themes.
void main() {
  themedGoldenTest(
    'UserRow',
    fileName: 'user_row',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'trailing follow (gradient)',
          child: SizedBox(
            width: 390,
            child: UserRow(
              username: 'iyabo.asooke',
              meta: 'Iyabo Aso-Oke House · designer',
              verified: true,
              trailing: UserRowTrailing.follow,
              onFollow: () {},
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'trailing following (quiet)',
          child: SizedBox(
            width: 390,
            child: UserRow(
              username: 'maisonadaora',
              meta: 'Adaora Okafor · designer',
              verified: true,
              trailing: UserRowTrailing.following,
              onFollowingTap: () {},
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'none (regular account)',
          child: const SizedBox(
            width: 390,
            child: UserRow(username: 'chloe.mr', meta: 'Chloe Mensah-Roberts'),
          ),
        ),
        GoldenTestScenario(
          name: 'avatar 32 (dense sheet)',
          child: SizedBox(
            width: 390,
            child: UserRow(
              username: 'yabathreadclub',
              meta: 'Yaba Thread Club · designer',
              avatarSize: AvatarSize.s32,
              trailing: UserRowTrailing.follow,
              onFollow: () {},
            ),
          ),
        ),
      ],
    ),
  );
}
