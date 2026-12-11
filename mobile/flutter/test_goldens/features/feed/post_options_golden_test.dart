import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/feed/presentation/post_delete_confirm.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';

/// F3-2 — the ⋯ sheet on your own post (Delete Post, no Report), on someone
/// else's (Report, no Delete), and the Delete Post confirm, both themes.
void main() {
  themedGoldenTest(
    'Post options and the delete confirm',
    fileName: 'post_options_delete',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <Widget>[
        GoldenTestScenario(
          name: 'own post',
          child: const SizedBox(
            width: 390,
            height: 330,
            child: Sheet(
              title: 'Post Options',
              child: PostOptionsMenu(
                canRequest: false,
                canBoost: false,
                canEditTags: true,
                canDelete: true,
                canReport: false,
              ),
            ),
          ),
        ),
        GoldenTestScenario(
          name: "someone else's post",
          child: const SizedBox(
            width: 390,
            height: 260,
            child: Sheet(
              title: 'Post Options',
              child: PostOptionsMenu(
                canRequest: true,
                canBoost: false,
                canEditTags: false,
                canDelete: false,
                canReport: true,
              ),
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'delete confirm',
          child: const SizedBox(
            width: 390,
            height: 280,
            child: Sheet(title: 'Delete Post?', child: PostDeleteConfirm()),
          ),
        ),
      ],
    ),
  );
}
