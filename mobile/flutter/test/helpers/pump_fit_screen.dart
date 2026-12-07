import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// The phone each platform frame is drawn for: iOS 393 x 852, Android
/// 412 x 915 (Figma file A).
Size phoneSize(TargetPlatform platform) => platform == TargetPlatform.iOS
    ? const Size(393, 852)
    : const Size(412, 915);

/// Pumps a full screen as the real app draws it: the token theme for
/// [brightness], the [platform] drawing, the l10n delegates and the given
/// provider [overrides], on a phone of that platform's frame size.
Future<void> pumpFitScreen(
  WidgetTester tester,
  Widget screen, {
  required Brightness brightness,
  required TargetPlatform platform,
  List<Override> overrides = const <Override>[],
  Size? size,
}) async {
  tester.view
    ..physicalSize = size ?? phoneSize(platform)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final base = brightness == Brightness.dark
      ? AppTheme.dark()
      : AppTheme.light();
  await tester.pumpWidget(
    ProviderScope(
      retry: appProviderRetry,
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(platform: platform),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}
