import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/capabilities_override.dart';
import '../../helpers/in_memory_persistence.dart';

/// The splash waits for the server's capabilities report, so the shell opens
/// on its answer: never a Reels tab or a LIVE ring the server has switched
/// off, even on a first launch with nothing kept from an earlier run.
void main() {
  const off = Capabilities(reels: false, live: false);

  Future<ScriptedCapabilitiesSource> boot(
    WidgetTester tester, {
    Capabilities? cached,
  }) async {
    final source = ScriptedCapabilitiesSource(cached: cached);
    await pumpBootedApp(
      tester,
      settle: false,
      reducedMotion: true,
      persistenceService: InMemoryPersistenceService()
        ..sessionToken = AuthRepositoryFake.fakeSessionToken,
      preferences: <String, Object>{},
      overrides: [capabilitiesFromSource(source)],
    );
    return source;
  }

  List<AppTab> tabs(WidgetTester tester) =>
      tester.widget<AppShell>(find.byType(AppShell)).tabs;

  testWidgets('a first launch waits under the splash for the answer', (
    tester,
  ) async {
    final source = await boot(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(BootScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(source.reads, hasLength(1));

    source.reads.single.complete(off);
    await tester.pumpAndSettle();
    expect(find.byType(BootScreen), findsNothing);
    expect(tabs(tester), isNot(contains(AppTab.reels)));
    expect(tabs(tester), hasLength(4));
  });

  testWidgets('past the wait it opens on the answer kept from the last run', (
    tester,
  ) async {
    await boot(tester, cached: off);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppShell), findsNothing);
    await tester.pump(kCapabilitiesWait);
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(tabs(tester), isNot(contains(AppTab.reels)));
  });

  testWidgets('with nothing kept and no answer it offers Try Again', (
    tester,
  ) async {
    final source = await boot(tester);
    // A first read that fails fast is tried twice more before it gives up.
    for (var attempt = 0; attempt < 3; attempt++) {
      await tester.pump(const Duration(seconds: 2));
      expect(source.reads, hasLength(attempt + 1));
      expect(find.text('Couldn’t reach Apparule'), findsNothing);
      source.reads.last.completeError(StateError('offline'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsNothing);
    expect(find.text('Couldn’t reach Apparule'), findsOneWidget);
    expect(find.text('Reels aren’t available yet'), findsNothing);

    await tester.tap(find.text('Try Again'));
    await tester.pump();
    expect(source.reads, hasLength(4));
    source.reads.last.complete(Capabilities.all);
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t reach Apparule'), findsNothing);
    expect(tabs(tester), contains(AppTab.reels));
  });

  testWidgets('a slow read with nothing kept keeps the splash until it fails', (
    tester,
  ) async {
    final source = await boot(tester);
    await tester.pump(kCapabilitiesWait);
    await tester.pump(const Duration(seconds: 2));
    // Nothing has failed yet: the waiting splash, never a false "couldn't".
    expect(find.byType(BootScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(find.text('Couldn’t reach Apparule'), findsNothing);
    source.reads.single.complete(off);
    await tester.pumpAndSettle();
    expect(tabs(tester), isNot(contains(AppTab.reels)));
  });

  testWidgets('a read that never answers fails in time, and Try Again reads '
      'again with the waiting splash', (tester) async {
    final source = await boot(tester);
    await tester.pump(CapabilitiesController.readTimeout);
    await tester.pump();
    expect(find.text('Couldn’t reach Apparule'), findsOneWidget);

    await tester.tap(find.text('Try Again'));
    await tester.pump();
    expect(source.reads, hasLength(2));
    expect(find.text('Couldn’t reach Apparule'), findsNothing);
    expect(find.byType(BootScreen), findsOneWidget);

    source.reads.last.complete(off);
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(tabs(tester), isNot(contains(AppTab.reels)));
  });
}
