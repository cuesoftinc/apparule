import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/first_action_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

class _SeededDraft extends EmailSignInDraft {
  @override
  EmailCodeDraft? build() => const EmailCodeDraft(
    address: 'grace@example.com',
    sent: EmailCodeSent(
      expiresIn: Duration(minutes: 10),
      resendAfter: Duration(seconds: 30),
    ),
  );
}

/// The iPad mini in portrait and in landscape.
const Size _portrait = Size(744, 1133);
const Size _landscape = Size(1133, 744);

/// One sign-in step on the iPad (C84): the whole window in portrait and in
/// landscape, the Welcome hero beside or above the step; both themes.
void _ipadGolden(
  String name,
  String fileName,
  Widget screen, {
  List<Override> overrides = const <Override>[],
  bool signedIn = false,
}) {
  GoldenTestScenario scenario(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      screen,
      size: size,
      overrides: overrides,
      authRepository: signedIn
          ? AuthRepositoryFake(initialSession: AuthRepositoryFake.seedSession)
          : null,
    ),
  );
  themedGoldenTest(
    name,
    fileName: fileName,
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        scenario('iPad portrait', _portrait),
        scenario('iPad landscape', _landscape),
      ],
    ),
  );
}

void main() {
  _ipadGolden(
    'SignInScreen iPad',
    'ipad_sign_in_screen',
    const SignInScreen(platform: AppPlatform.ios),
  );
  _ipadGolden(
    'EmailRequestScreen iPad',
    'ipad_email_request_screen',
    const EmailRequestScreen(platform: AppPlatform.ios),
  );
  _ipadGolden(
    'EmailCodeScreen iPad',
    'ipad_email_code_screen',
    const EmailCodeScreen(platform: AppPlatform.ios),
    overrides: <Override>[
      emailSignInDraftProvider.overrideWith(_SeededDraft.new),
    ],
  );
  _ipadGolden(
    'AgeConsentScreen iPad',
    'ipad_age_consent_screen',
    const AgeConsentScreen(platform: AppPlatform.ios),
    signedIn: true,
  );
  _ipadGolden(
    'FirstActionScreen iPad',
    'ipad_first_action_screen',
    const FirstActionScreen(platform: AppPlatform.ios),
    signedIn: true,
  );
}
