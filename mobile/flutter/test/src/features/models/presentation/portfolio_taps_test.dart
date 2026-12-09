import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/presentation/model_profile_screen.dart';
import 'package:apparule/src/features/models/presentation/model_tile.dart';
import 'package:apparule/src/features/models/presentation/portfolio_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/pump_app.dart';

/// Taps on a model profile: a Portfolio tile opens its picture full screen,
/// a Tagged Looks tile opens that post.
void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 1800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a Portfolio tile opens its picture and swipes to the next', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpApp(
      const ModelProfileScreen(username: 'ines.benali'),
      reducedMotion: true,
      modelsRepository: ModelsRepositoryFake(),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ModelTile).first);
    await tester.pumpAndSettle();

    expect(find.byType(PortfolioViewer), findsOneWidget);
    expect(find.text('Runway show 1'), findsWidgets);
    expect(find.text('1 / 4'), findsOneWidget);

    await tester.flingFrom(const Offset(320, 500), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('2 / 4'), findsOneWidget);
    expect(find.text('Campaign shoot 2'), findsWidgets);

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PortfolioViewer), findsNothing);
  });

  testWidgets('a Tagged Looks tile opens that post', (tester) async {
    tester.view
      ..physicalSize = const Size(393, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      earningsRepository: EarningsRepositoryFake(
        viewer: 'maisonadaora',
        resolveDelay: Duration.zero,
      ),
      modelsRepository: ModelsRepositoryFake(),
    );
    routerOf(tester).go(const ModelRoute(username: 'ines.benali').location);
    await tester.pumpAndSettle();

    // Four portfolio tiles, then the one tagged look.
    final tiles = find.byType(ModelTile);
    expect(tiles, findsNWidgets(5));
    await tester.ensureVisible(tiles.last);
    await tester.tap(tiles.last);
    await tester.pumpAndSettle();

    expect(find.byType(PostDetailScreen), findsOneWidget);
  });
}
