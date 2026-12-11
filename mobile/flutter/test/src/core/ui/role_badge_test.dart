import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/live_chat_parts.dart';
import 'package:apparule/src/core/ui/role_badge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

Widget _comment({bool press = false, bool buyer = false}) => Scaffold(
  body: CommentRow(
    name: 'chloe.mr',
    image: null,
    text: 'Gorgeous',
    age: '2h',
    pressVerified: press,
    buyerVerified: buyer,
  ),
);

void main() {
  testWidgets('a verified press commenter shows the press mark by the name', (
    tester,
  ) async {
    await tester.pumpApp(_comment(press: true));
    expect(find.byType(VerifiedDisc), findsOneWidget);
    expect(find.bySemanticsLabel('Verified Press'), findsOneWidget);
    expect(find.bySemanticsLabel('Verified Buyer'), findsNothing);
  });

  testWidgets('a verified buyer commenter shows the buyer mark', (
    tester,
  ) async {
    await tester.pumpApp(_comment(buyer: true));
    expect(find.bySemanticsLabel('Verified Buyer'), findsOneWidget);
    expect(find.bySemanticsLabel('Verified Press'), findsNothing);
  });

  testWidgets('an ordinary commenter shows no mark', (tester) async {
    await tester.pumpApp(_comment());
    expect(find.byType(VerifiedDisc), findsNothing);
  });

  testWidgets('the press mark opens the commenter’s press profile', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpApp(
      Scaffold(
        body: CommentRow(
          name: 'chloe.mr',
          image: null,
          text: 'Gorgeous',
          age: '2h',
          pressVerified: true,
          onPressVerified: () => opened++,
        ),
      ),
    );
    await tester.tap(find.byType(VerifiedDisc));
    expect(opened, 1);
  });

  testWidgets('live chat shows the marks by a verified commenter’s name', (
    tester,
  ) async {
    await tester.pumpApp(
      const Scaffold(
        body: LiveCommentRow(
          name: 'chloe.mr',
          image: null,
          text: 'Wow',
          pressVerified: true,
          buyerVerified: true,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Verified Press'), findsOneWidget);
    expect(find.bySemanticsLabel('Verified Buyer'), findsOneWidget);
  });

  testWidgets('live chat shows no mark for an ordinary commenter', (
    tester,
  ) async {
    await tester.pumpApp(
      const Scaffold(
        body: LiveCommentRow(name: 'temi', image: null, text: 'Wow'),
      ),
    );
    expect(find.byType(VerifiedDisc), findsNothing);
  });
}
