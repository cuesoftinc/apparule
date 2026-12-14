import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import '../adaptive/adaptive_helpers.dart';

/// The shell's You avatar and name are the signed-in account's, never the
/// sample persona's: the tab bar (routes.dart), the side rail
/// (adaptive_host.dart) and another person's profile bar.
const SignedInViewer _aicha = SignedInViewer(
  id: 'acct-aicha',
  username: 'aicha.kone',
  displayName: 'Aicha Kone',
  avatarUrl: '/social/avatars/aicha.kone.jpg',
);

const AssetImage _aichaImage = AssetImage(
  'assets/seed/dev/social/avatars/aicha.kone.jpg',
);

/// The picture behind its decode size (every picture is a ResizeImage).
ImageProvider<Object>? _source(ImageProvider<Object>? image) =>
    image is ResizeImage ? image.imageProvider : image;

Future<void> _boot(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{},
    signedInViewer: _aicha,
  );
}

void main() {
  testWidgets('the phone tab bar shows the signed-in account', (tester) async {
    await _boot(tester, const Size(393, 852));
    final shell = tester.widget<AppShell>(find.byType(AppShell));
    expect(shell.youName, 'Aicha Kone');
    expect(_source(shell.youImage), _aichaImage);
  });

  testWidgets('the iPad side rail shows the signed-in account', (tester) async {
    await _boot(tester, const Size(1194, 834));
    final rail = tester.widget<AppSideRail>(find.byType(AppSideRail));
    expect(rail.youName, 'Aicha Kone');
    expect(_source(rail.youImage), _aichaImage);
  });

  testWidgets('another person’s profile bar shows the signed-in account', (
    tester,
  ) async {
    await _boot(tester, const Size(393, 852));
    routerOf(
      tester,
    ).go(const PublicProfileRoute(username: 'maisonadaora').location);
    await tester.pumpAndSettle();
    final bar = tester.widget<ProfileShellBar>(find.byType(ProfileShellBar));
    expect(bar.youName, 'Aicha Kone');
    expect(_source(bar.youImage), _aichaImage);
  });
}
