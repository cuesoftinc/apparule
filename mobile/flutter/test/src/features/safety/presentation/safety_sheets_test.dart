import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  late SafetyRepositoryFake safety;

  Future<void> open(
    WidgetTester tester,
    ReportSubject subject, {
    String? blockUsername,
    String? blockName,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    safety = SafetyRepositoryFake();
    await tester.pumpApp(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showReportSheet(
                context,
                subject,
                blockUsername: blockUsername,
                blockName: blockName,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      safetyRepository: safety,
      reducedMotion: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  final submit = find.widgetWithText(Button, 'Submit Report');

  for (final (kind, title) in <(ReportSubjectKind, String)>[
    (ReportSubjectKind.post, 'Report Post'),
    (ReportSubjectKind.comment, 'Report Comment'),
    (ReportSubjectKind.reel, 'Report Reel'),
    (ReportSubjectKind.story, 'Report Story'),
    (ReportSubjectKind.account, 'Report Profile'),
    (ReportSubjectKind.message, 'Report Message'),
    (ReportSubjectKind.live, 'Report Live Stream'),
    (ReportSubjectKind.event, 'Report Event'),
  ]) {
    testWidgets('the Report Sheet for a ${kind.name} files its report', (
      tester,
    ) async {
      await open(tester, ReportSubject(kind, 'id-1'));
      expect(find.text(title), findsWidgets);
      expect(tester.widget<Button>(submit).onPressed, isNull);
      await tester.tap(find.text('Hate or harassment'));
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Report sent'), findsOneWidget);
      expect(safety.filedReports.single.subject, ReportSubject(kind, 'id-1'));
      expect(safety.filedReports.single.reason, ReportReason.harassment);
    });
  }

  for (final kind in <ReportSubjectKind>[
    ReportSubjectKind.post,
    ReportSubjectKind.comment,
    ReportSubjectKind.liveComment,
    ReportSubjectKind.reel,
    ReportSubjectKind.story,
    ReportSubjectKind.account,
    ReportSubjectKind.message,
    ReportSubjectKind.live,
    ReportSubjectKind.event,
    ReportSubjectKind.conversation,
    ReportSubjectKind.ad,
  ]) {
    testWidgets('a ${kind.name} report offers Child Safety, sent as '
        'minor_safety', (tester) async {
      await open(tester, ReportSubject(kind, 'id-1'));
      await tester.ensureVisible(find.text('Child Safety'));
      await tester.tap(find.text('Child Safety'));
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(safety.filedReports.single.reason, ReportReason.minorSafety);
      expect(safety.filedReports.single.reason.wireName, 'minor_safety');
      expect(safety.filedReports.single.detail, isNull);
    });
  }

  testWidgets('Not fashion sends reason other with a note', (tester) async {
    await open(tester, const ReportSubject(ReportSubjectKind.post, 'p1'));
    await tester.tap(find.text('Not fashion'));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(safety.filedReports.single.reason, ReportReason.other);
    expect(safety.filedReports.single.detail, 'Not fashion');
  });

  testWidgets('a 429 on a report says to slow down', (tester) async {
    await open(tester, const ReportSubject(ReportSubjectKind.post, 'p1'));
    safety.failNext = RateLimitedError('too many');
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t send your report'), findsOneWidget);
    expect(
      find.text('You’ve sent a lot of reports. Try again in a little while.'),
      findsOneWidget,
    );
    expect(find.text('Check your connection and try again.'), findsNothing);
  });

  testWidgets('a failed send shows the error and Try Again resends', (
    tester,
  ) async {
    await open(tester, const ReportSubject(ReportSubjectKind.post, 'p1'));
    safety.failNext = Exception('500');
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t send your report'), findsOneWidget);
    expect(safety.filedReports, isEmpty);
    // The error banner pushes the button below the fold of the sheet's body.
    await tester.ensureVisible(find.widgetWithText(Button, 'Try Again'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Report sent'), findsOneWidget);
    expect(safety.filedReports, hasLength(1));
  });

  testWidgets('Sent offers Block, and Block Confirm blocks the account', (
    tester,
  ) async {
    await open(
      tester,
      const ReportSubject(ReportSubjectKind.post, 'p1'),
      blockUsername: 'zainab',
      blockName: 'Atelier Zainab',
    );
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block Atelier Zainab'));
    await tester.pumpAndSettle();
    expect(find.text('@zainab'), findsOneWidget);
    await tester.tap(find.widgetWithText(Button, 'Block Atelier Zainab'));
    await tester.pumpAndSettle();
    expect(await safety.isBlocked('zainab'), isTrue);
  });

  testWidgets('a failed block shows the error and Cancel leaves it open', (
    tester,
  ) async {
    await open(
      tester,
      const ReportSubject(ReportSubjectKind.account, 'zainab'),
      blockName: 'Atelier Zainab',
    );
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    safety.failNext = Exception('500');
    await tester.tap(find.text('Block Atelier Zainab'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Block Atelier Zainab'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t block this account'), findsOneWidget);
    expect(await safety.isBlocked('zainab'), isFalse);
    await tester.tap(find.widgetWithText(Button, 'Try Again'));
    await tester.pumpAndSettle();
    expect(await safety.isBlocked('zainab'), isTrue);
  });
}
