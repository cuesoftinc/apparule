import 'package:apparule/src/core/ui/avatar.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('Avatar', () {
    testWidgets('renders initials when no image is provided', (tester) async {
      await tester.pumpApp(const Avatar(name: 'Aisha Garba Atelier'));
      expect(find.text('AG'), findsOneWidget);
    });

    testWidgets('username separators drive the initials split', (tester) async {
      await tester.pumpApp(const Avatar(name: 'aisha.garba.atelier'));
      expect(find.text('AG'), findsOneWidget);
    });

    testWidgets('a photo that fails to load leaves the initials, not a blank', (
      tester,
    ) async {
      await tester.pumpApp(
        const Avatar(
          name: 'Aisha Garba Atelier',
          image: AssetImage('assets/seed/dev/missing.jpg'),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('AG'), findsOneWidget);
    });

    testWidgets('semantics label is the name', (tester) async {
      await tester.pumpApp(const Avatar(name: 'Aisha Garba Atelier'));
      expect(find.bySemanticsLabel('Aisha Garba Atelier'), findsOneWidget);
    });

    testWidgets('designer-verified badge is announced', (tester) async {
      await tester.pumpApp(
        const Avatar(
          name: 'Aisha Garba Atelier',
          badge: AvatarBadge.designerVerified,
        ),
      );
      expect(find.bySemanticsLabel('Verified designer'), findsOneWidget);
    });

    test('freshnessRing maps the MI-11 ladder', () {
      expect(Avatar.freshnessRing('fresh'), AvatarRing.gradient);
      expect(Avatar.freshnessRing('aging'), AvatarRing.amber);
      expect(Avatar.freshnessRing('stale'), AvatarRing.gray);
      expect(Avatar.freshnessRing(null), AvatarRing.gray);
    });
  });
}
