import 'dart:async';

import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/under_review_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_variant.dart';

/// A fake whose review read waits for the test, or fails.
class _Safety extends SafetyRepositoryFake {
  _Safety({this.hold, this.fail = false});

  final Completer<void>? hold;
  final bool fail;

  @override
  Future<ReviewItem> reviewItem(String id) async {
    await hold?.future;
    if (fail) throw Exception('offline');
    return super.reviewItem(id);
  }
}

void main() {
  final item = ReviewItem(
    id: 'p1',
    title: 'Strapless Ankara dress, cut to your measurements.',
    postedAt: DateTime(2026, 12, 6, 9),
  );

  Future<void> pump(
    WidgetTester tester,
    SafetyRepository safety,
    ScreenVariant variant, {
    bool settle = true,
  }) async {
    await tester.pumpVariant(
      const UnderReviewScreen(id: 'p1'),
      variant,
      safetyRepository: safety,
      reducedMotion: true,
    );
    if (!settle) await tester.pump();
  }

  for (final variant in kScreenVariants) {
    group('Under Review (${variant.name})', () {
      testWidgets('the item, its step and what happens next', (tester) async {
        final safety = SafetyRepositoryFake()..reviewItems['p1'] = item;
        await pump(tester, safety, variant);
        expect(find.text('Under Review'), findsOneWidget);
        expect(find.text('Your post is under review'), findsOneWidget);
        expect(find.text(item.title), findsOneWidget);
        expect(find.textContaining('Hidden until reviewed'), findsOneWidget);
        expect(find.text('Step 2 of 4 · In Review'), findsOneWidget);
        expect(
          tester.widget<AppStepIndicator>(find.byType(AppStepIndicator)).steps,
          4,
        );
        for (final line in <String>[
          'What Happens Next',
          'A person checks it against the Community Guidelines.',
          'You get a notification as soon as we decide.',
          'If we remove it, you can appeal once.',
          'Back to Profile',
          'Read Community Guidelines',
        ]) {
          expect(find.text(line), findsOneWidget, reason: line);
        }
      });

      testWidgets('Loading draws skeletons with the actions off', (
        tester,
      ) async {
        final safety = _Safety(hold: Completer<void>());
        await pump(tester, safety, variant, settle: false);
        expect(find.byType(Skeleton), findsWidgets);
        expect(
          tester
              .widget<Button>(find.widgetWithText(Button, 'Back to Profile'))
              .onPressed,
          isNull,
        );
      });

      testWidgets('Error says so and Try Again reads once more', (
        tester,
      ) async {
        final safety = _Safety(fail: true);
        await pump(tester, safety, variant);
        expect(find.text('Couldn’t load this review'), findsOneWidget);
        expect(find.text('Try Again'), findsOneWidget);
        expect(find.text('Back to Profile'), findsNothing);
      });

      testWidgets('an item that is not the viewer’s is No Access', (
        tester,
      ) async {
        await pump(tester, SafetyRepositoryFake(), variant);
        expect(find.text('This item is not available'), findsOneWidget);
        expect(find.text('Your post is under review'), findsNothing);
        expect(find.text('Back to Profile'), findsOneWidget);
      });
    });
  }
}
