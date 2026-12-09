import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:flutter_test/flutter_test.dart';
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

final List<Override> _seeded = <Override>[
  emailSignInDraftProvider.overrideWith(_SeededDraft.new),
];

/// Email Code Entry (Figma iOS 68:685 and Android 69:730) and Email Code
/// Error (68:749 and 69:793); both themes.
void main() {
  themedGoldenTest(
    'EmailCodeScreen entry',
    fileName: 'email_code_screen_entry',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'iOS',
          child: screenFrame(
            const EmailCodeScreen(platform: AppPlatform.ios),
            overrides: _seeded,
          ),
        ),
        GoldenTestScenario(
          name: 'Android',
          child: screenFrame(
            const EmailCodeScreen(platform: AppPlatform.android),
            overrides: _seeded,
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'EmailCodeScreen error',
    fileName: 'email_code_screen_error',
    whilePerforming: (tester) async {
      await tester.enterText(find.byType(TextField).first, '000000');
      await tester.pump();
      await tester.tap(find.text('Verify Code').first);
      await tester.pumpAndSettle();
      return null;
    },
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'wrong code (Android)',
          child: screenFrame(
            const EmailCodeScreen(platform: AppPlatform.android),
            overrides: _seeded,
            authRepository: AuthRepositoryFake(),
          ),
        ),
      ],
    ),
  );
}
