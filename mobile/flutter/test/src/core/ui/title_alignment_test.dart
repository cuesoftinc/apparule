import 'package:apparule/src/core/ui/app_bar.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

/// Title alignment, position and spacing of the shared header parts at the
/// Figma frame widths: iOS 393 x 852, Android 412 x 915 (file A, Header set
/// 18:223, Page Lead 734:67266). Positions are Figma's, 2 dp tolerance. The
/// Android inline title is centred by the owner's ruling of 5 Dec 2026
/// (Figma 36:750 left-aligns it after the 80 px slot).
class _Frame {
  const _Frame(this.name, this.platform, this.target, this.size);

  final String name;
  final AppPlatform platform;
  final TargetPlatform target;
  final Size size;

  bool get ios => platform == AppPlatform.ios;
}

const List<_Frame> _frames = <_Frame>[
  _Frame('iOS', AppPlatform.ios, TargetPlatform.iOS, Size(393, 852)),
  _Frame(
    'Android',
    AppPlatform.android,
    TargetPlatform.android,
    Size(412, 915),
  ),
];

const double _tol = 2;

void main() {
  for (final f in _frames) {
    group('${f.name} ${f.size.width.toInt()} dp', () {
      testWidgets('inline header: title centred, back and action on the '
          'Figma sides', (tester) async {
        await pumpComponent(
          tester,
          AppHeader(
            title: 'What’s Your Email?',
            onBack: () {},
            backLabel: 'Back',
            trailing: const AppHeaderAction(label: 'Help', onPressed: _noop),
            platform: f.platform,
          ),
          size: f.size,
          platform: f.target,
          alignment: Alignment.topCenter,
        );
        final title = tester.getRect(find.text('What’s Your Email?'));
        final back = tester.getRect(find.bySemanticsLabel('Back'));
        final action = tester.getRect(find.byType(AppHeaderAction));
        final header = tester.getRect(find.byType(AppHeader));

        expect(title.center.dx, closeTo(f.size.width / 2, _tol));
        // Header 44 (iOS) or 52 (Android) tall; the 22 px title is centred in
        // the 44 / 48 px row.
        expect(header.height, f.ios ? 44 : 52);
        expect(title.center.dy, closeTo(f.ios ? 22 : 26, _tol));
        // Back control 44 px, 20 px (iOS) or 12 px (Android) from the edge.
        expect(back.left, closeTo(f.ios ? 20 : 12, _tol));
        // The action control ends at the trailing slot edge (20 or 12 from
        // the screen edge).
        expect(action.right, closeTo(f.size.width - (f.ios ? 20 : 12), _tol));
      });

      testWidgets('a long inline title stays centred and clear of both '
          'slots', (tester) async {
        const long = 'Ankara maxi skirt with structured waistband and train';
        await pumpComponent(
          tester,
          AppHeader(
            title: long,
            onBack: () {},
            backLabel: 'Back',
            trailing: const AppHeaderAction(label: 'Help', onPressed: _noop),
            platform: f.platform,
          ),
          size: f.size,
          platform: f.target,
          alignment: Alignment.topCenter,
        );
        final title = tester.getRect(find.text(long));
        final inset = f.ios ? 20 : 12;
        expect(title.center.dx, closeTo(f.size.width / 2, _tol));
        expect(title.left, greaterThanOrEqualTo(inset + 80 - _tol));
        expect(
          title.right,
          lessThanOrEqualTo(f.size.width - inset - 80 + _tol),
        );
      });

      testWidgets('large-title call shape draws the inline title and the '
          'compact page lead under the status bar clearance', (tester) async {
        await pumpComponent(
          tester,
          AppHeader(
            style: AppHeaderStyle.largeTitle,
            title: 'Your Body',
            eyebrow: 'Built from Your 2 Photos',
            heading: 'Your 3D Body',
            onBack: () {},
            backLabel: 'Back',
            platform: f.platform,
          ),
          size: f.size,
          platform: f.target,
          alignment: Alignment.topCenter,
        );
        final title = tester.getRect(find.text('Your 3D Body'));
        final lead = tester.getRect(find.text('Built from Your 2 Photos'));
        final leadBox = tester.getRect(find.byType(AppPageLead));
        expect(find.text('Your Body'), findsNothing);
        expect(title.center.dx, closeTo(f.size.width / 2, _tol));
        expect(leadBox.top, closeTo(f.ios ? 44 : 52, _tol));
        expect(leadBox.height, lessThan(40));
        expect(lead.left, closeTo(16, _tol));
        expect(lead.top, closeTo((f.ios ? 44 : 52) + 4, _tol));
      });

      testWidgets('page lead is as tall as its lines, no taller', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          const AppPageLead(eyebrow: 'From Your 2 Photos'),
          size: f.size,
          platform: f.target,
          alignment: Alignment.topCenter,
        );
        expect(tester.getSize(find.byType(AppPageLead)).height, lessThan(40));
      });

      testWidgets('header page: title centred, pinned actions end '
          '${f.ios ? 34 : 24} dp above the bottom edge', (tester) async {
        await pumpComponent(
          tester,
          AppHeaderPage(
            heading: 'Settings',
            backLabel: 'Back',
            onBack: () {},
            body: const SizedBox.expand(),
            actions: <Widget>[
              Button(
                label: 'Save',
                expand: true,
                platform: f.platform,
                onPressed: () {},
              ),
            ],
          ),
          size: f.size,
          platform: f.target,
        );
        final title = tester.getRect(find.text('Settings'));
        final button = tester.getRect(find.byType(Button));
        expect(title.center.dx, closeTo(f.size.width / 2, _tol));
        expect(title.center.dy, closeTo(f.ios ? 22 : 26, _tol));
        expect(button.bottom, closeTo(f.size.height - (f.ios ? 34 : 24), _tol));
        expect(button.left, closeTo(16, _tol));
        expect(button.height, 44);
      });

      testWidgets('sub top bar: title centred, bar is the header height', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          Scaffold(
            appBar: AppTopBar(
              kind: AppTopBarKind.sub,
              title: 'Post',
              onBack: () {},
              platform: f.platform,
            ),
          ),
          size: f.size,
          platform: f.target,
        );
        final title = tester.getRect(find.text('Post'));
        expect(title.center.dx, closeTo(f.size.width / 2, _tol));
        expect(title.center.dy, closeTo(f.ios ? 22 : 26, _tol));
      });

      testWidgets('auth step: title, lead, field block and Send button sit '
          'on the Figma rows', (tester) async {
        await pumpComponent(
          tester,
          AuthStepScaffold(
            header: AppHeader(
              title: 'What’s Your Email?',
              onBack: () {},
              backLabel: 'Back',
              platform: f.platform,
            ),
            lead: const AppPageLead(
              eyebrow: 'Step 1 of 2',
              subtitle: 'Code sent.',
            ),
            body: const SizedBox(
              width: double.infinity,
              height: 96,
              child: Align(alignment: Alignment.topLeft, child: Text('Field')),
            ),
            actions: Button(
              label: 'Send Code',
              expand: true,
              platform: f.platform,
              onPressed: () {},
            ),
          ),
          size: f.size,
          platform: f.target,
        );
        final title = tester.getRect(find.text('What’s Your Email?'));
        final lead = tester.getRect(find.text('Step 1 of 2'));
        final subtitle = tester.getRect(find.text('Code sent.'));
        final field = tester.getRect(find.text('Field'));
        final button = tester.getRect(find.byType(Button));

        expect(title.center.dx, closeTo(f.size.width / 2, _tol));
        expect(title.center.dy, closeTo(f.ios ? 22 : 26, _tol));
        // Lead: header bottom + 4 px, 16 px from the left.
        expect(lead.left, closeTo(16, _tol));
        expect(lead.top, closeTo((f.ios ? 44 : 52) + 4, _tol));
        expect(subtitle.left, closeTo(16, _tol));
        // Field block: 8 px under the lead, 16 px from the left.
        expect(field.left, closeTo(16, _tol));
        expect(
          field.top,
          closeTo(tester.getRect(find.byType(AppPageLead)).bottom + 8, _tol),
        );
        // Send Code: 16 px sides, 34 px above the bottom edge.
        expect(button.left, closeTo(16, _tol));
        expect(button.width, closeTo(f.size.width - 32, _tol));
        expect(button.bottom, closeTo(f.size.height - 34, _tol));
        expect(button.height, 44);
      });

      testWidgets('profile and reels headers centre their title between '
          'two 44 dp slots', (tester) async {
        for (final style in <AppHeaderStyle>[
          AppHeaderStyle.profile,
          AppHeaderStyle.reels,
        ]) {
          await pumpComponent(
            tester,
            AppHeader(
              style: style,
              title: '@ibukun',
              onBack: () {},
              backLabel: 'Back',
              trailing: const SizedBox(width: 44, height: 44),
              platform: f.platform,
            ),
            size: f.size,
            platform: f.target,
            alignment: Alignment.topCenter,
          );
          final title = tester.getRect(find.text('@ibukun'));
          final back = tester.getRect(find.bySemanticsLabel('Back'));
          expect(
            title.center.dx,
            closeTo(f.size.width / 2, _tol),
            reason: '${style.name} title',
          );
          expect(back.left, closeTo(8, _tol), reason: '${style.name} back');
        }
      });

      testWidgets('chat header: identity sits left after the back button', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          AppHeader(
            style: AppHeaderStyle.chat,
            onBack: () {},
            backLabel: 'Back',
            center: const Text('Obiageli Nnamdi'),
            trailing: const SizedBox(width: 44, height: 44),
            platform: f.platform,
          ),
          size: f.size,
          platform: f.target,
          alignment: Alignment.topCenter,
        );
        final name = tester.getRect(find.text('Obiageli Nnamdi'));
        final back = tester.getRect(find.bySemanticsLabel('Back'));
        expect(tester.getSize(find.byType(AppHeader)).height, 56);
        expect(back.left, closeTo(4, _tol));
        expect(name.left, closeTo(4 + 44 + 4, _tol));
      });
    });
  }
}

void _noop() {}
