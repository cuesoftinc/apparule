import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/model_tag_chips.dart';
import 'package:apparule/src/features/models/presentation/model_tag_step.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

ModelRef _model(String username, String name) =>
    ModelRef(id: username, username: username, displayName: name);

Post _post({List<ModelRef> tags = const <ModelRef>[]}) => Post(
  id: 'post-x',
  designer: const PostDesigner(
    id: 'maisonadaora',
    username: 'maisonadaora',
    displayName: 'Maison Adaora',
  ),
  caption: 'Gown',
  styleTags: const <String>[],
  media: const <PostMedia>[],
  likeCount: 0,
  commentCount: 0,
  createdAt: DateTime(2026, 12),
  currency: '',
  modelTags: tags,
);

/// A step that keeps its own list, as the composer does.
class _Host extends StatefulWidget {
  const _Host({required this.initial, required this.report});

  final List<ModelRef> initial;
  final ValueChanged<List<ModelRef>> report;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<ModelRef> _tagged = widget.initial;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: ModelTagStep(
      tagged: _tagged,
      onChanged: (next) {
        widget.report(next);
        setState(() => _tagged = next);
      },
    ),
  );
}

void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('Tag Models step', () {
    testWidgets('searches by username and tags a model as a chip', (
      tester,
    ) async {
      phone(tester);
      List<ModelRef>? reported;
      await tester.pumpApp(
        Scaffold(
          body: _Host(
            initial: const <ModelRef>[],
            report: (next) => reported = next,
          ),
        ),
        reducedMotion: true,
        modelsRepository: ModelsRepositoryFake(),
      );

      await tester.tap(find.text('Add Models'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ines');
      await tester.pumpAndSettle();
      expect(find.text('Inès Benali'), findsOneWidget);
      expect(find.text('Marcus Bellamy'), findsNothing);

      await tester.tap(find.text('Add').last);
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(reported!.single.username, 'ines.benali');
      expect(find.text('Inès Benali'), findsOneWidget);
    });

    testWidgets('five tags close the picker and say so', (tester) async {
      phone(tester);
      await tester.pumpApp(
        Scaffold(
          body: _Host(
            initial: <ModelRef>[
              for (var i = 0; i < maxModelTags; i++) _model('m$i', 'Model $i'),
            ],
            report: (_) {},
          ),
        ),
        reducedMotion: true,
        modelsRepository: ModelsRepositoryFake(),
      );

      expect(find.text('Add Models'), findsNothing);
      expect(find.text('Up to 5 models per look.'), findsOneWidget);
    });

    testWidgets('removing a chip drops the model', (tester) async {
      phone(tester);
      List<ModelRef>? reported;
      await tester.pumpApp(
        Scaffold(
          body: _Host(
            initial: <ModelRef>[_model('a', 'Aya'), _model('b', 'Bola')],
            report: (next) => reported = next,
          ),
        ),
        reducedMotion: true,
        modelsRepository: ModelsRepositoryFake(),
      );

      await tester.tap(find.bySemanticsLabel(RegExp('Aya')).first);
      await tester.pumpAndSettle();

      expect(reported!.map((m) => m.username), <String>['b']);
    });
  });

  group('Model chips on a post', () {
    testWidgets('draw nothing without tags', (tester) async {
      phone(tester);
      await tester.pumpApp(
        Scaffold(body: ModelTagChips(post: _post())),
        reducedMotion: true,
      );

      expect(find.text('Models'), findsNothing);
    });

    testWidgets('list the tagged models', (tester) async {
      phone(tester);
      await tester.pumpApp(
        Scaffold(
          body: ModelTagChips(
            post: _post(
              tags: <ModelRef>[
                _model('ines.benali', 'Inès Benali'),
                _model('aicha.kone', 'Aïcha Koné'),
              ],
            ),
          ),
        ),
        reducedMotion: true,
        signedInViewer: const SignedInViewer(
          id: 'x',
          username: 'x',
          displayName: 'X',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Models'), findsOneWidget);
      expect(find.text('Inès Benali'), findsOneWidget);
      expect(find.text('Aïcha Koné'), findsOneWidget);
      expect(find.text('Remove My Tag'), findsNothing);
    });

    testWidgets('a tagged model removes only their own tag', (tester) async {
      phone(tester);
      final repo = ModelsRepositoryFake(viewer: 'ines.benali');
      await repo.setPostModelTags('post-x', <String>[
        'ines.benali',
        'aicha.kone',
      ]);
      await tester.pumpApp(
        Scaffold(
          body: ModelTagChips(
            post: _post(
              tags: <ModelRef>[
                _model('ines.benali', 'Inès Benali'),
                _model('aicha.kone', 'Aïcha Koné'),
              ],
            ),
          ),
        ),
        reducedMotion: true,
        modelsRepository: repo,
        signedInViewer: const SignedInViewer(
          id: 'ines.benali',
          username: 'ines.benali',
          displayName: 'Inès Benali',
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Remove My Tag'));
      await tester.pumpAndSettle();

      expect(find.text('Inès Benali'), findsNothing);
      expect(find.text('Aïcha Koné'), findsOneWidget);
      expect(find.text('Remove My Tag'), findsNothing);
      expect(repo.tagsOf('post-x').map((m) => m.username), <String>[
        'aicha.kone',
      ]);
    });
  });
}
