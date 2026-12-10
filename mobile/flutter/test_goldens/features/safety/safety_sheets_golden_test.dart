import 'dart:async';

import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/blocked_accounts_screen.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// F3-7 safety on mobile: the Report Sheet for a comment and for an account
/// (C11 and C9), its Sent state with Block, the Block Confirm, and the
/// Blocked Accounts list with Unblock; both themes.
void main() {
  Widget host(Widget Function(BuildContext) open, {String label = 'open'}) =>
      screenFrame(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => unawaited(
                  Future<void>.sync(() => open(context)),
                ),
                child: Text(label),
              ),
            ),
          ),
        ),
        safetyRepository: SafetyRepositoryFake(),
      );

  Interaction openIt() => (tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return null;
  };

  themedGoldenTest(
    'Report Sheet for a comment',
    fileName: 'report_comment_sheet',
    whilePerforming: openIt(),
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Report Comment',
          child: host(
            (context) => reportComment(context, id: 'c1', author: 'ada'),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Report Sheet for an account',
    fileName: 'report_account_sheet',
    whilePerforming: openIt(),
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Report Profile',
          child: host(
            (context) => showReportSheet(
              context,
              const ReportSubject(ReportSubjectKind.account, 'ada'),
            ),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Report Sheet sent, with Block offered',
    fileName: 'report_account_sent',
    whilePerforming: (tester) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hate or harassment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();
      return null;
    },
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Report sent',
          child: host(
            (context) => showReportSheet(
              context,
              const ReportSubject(ReportSubjectKind.account, 'ada'),
              blockName: 'Ada',
            ),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Block Confirm',
    fileName: 'block_confirm_sheet',
    whilePerforming: openIt(),
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Block Confirm',
          child: host(
            (context) => showBlockSheet(context, 'ada', displayName: 'Ada Eze'),
          ),
        ),
      ],
    ),
  );

  final listed = SafetyRepositoryFake();
  unawaited(listed.block('noor'));
  unawaited(listed.block('kente.house'));
  themedGoldenTest(
    'Blocked Accounts',
    fileName: 'blocked_accounts',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'two blocked',
          child: screenFrame(
            const BlockedAccountsScreen(),
            safetyRepository: listed,
          ),
        ),
        GoldenTestScenario(
          name: 'empty',
          child: screenFrame(
            const BlockedAccountsScreen(),
            safetyRepository: SafetyRepositoryFake(),
          ),
        ),
      ],
    ),
  );
}
