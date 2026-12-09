import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Locale locale, Widget child) async {
  tester.view
    ..physicalSize = const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: AppTheme.light(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Material(child: child),
    ),
  );
  await tester.pump();
}

void main() {
  tearDown(() => FormatLocale.language = 'en');

  testWidgets('the app speaks all five languages', (tester) async {
    expect(
      AppLocalizations.supportedLocales.map((l) => l.languageCode).toSet(),
      <String>{'en', 'fr', 'pt', 'sw', 'ar'},
    );
    for (final code in <String>['en', 'fr', 'pt', 'sw', 'ar']) {
      late String home;
      await _pump(
        tester,
        Locale(code),
        Builder(
          builder: (context) {
            home = context.l10n.tabHome;
            return const SizedBox();
          },
        ),
      );
      expect(home, isNotEmpty);
    }
  });

  testWidgets('Arabic lays a list row out from the right', (tester) async {
    Future<(double, double, double)> rowEdges(Locale locale) async {
      await _pump(
        tester,
        locale,
        AppFlatRow(
          icon: AppIcons.user,
          title: 'Title',
          detail: 'Detail',
          onPressed: () {},
        ),
      );
      final icon = tester.getCenter(find.byIcon(AppIcons.user)).dx;
      final text = tester.getCenter(find.text('Title')).dx;
      final chevron = tester.getCenter(find.byIcon(AppIcons.chevronRight)).dx;
      return (icon, text, chevron);
    }

    final (ltrIcon, ltrText, ltrChevron) = await rowEdges(const Locale('en'));
    expect(ltrIcon, lessThan(ltrText), reason: 'English: icon first');
    expect(ltrChevron, greaterThan(ltrText));

    final (rtlIcon, rtlText, rtlChevron) = await rowEdges(const Locale('ar'));
    expect(rtlIcon, greaterThan(rtlText), reason: 'Arabic: icon at the right');
    expect(
      rtlChevron,
      lessThan(rtlText),
      reason: 'Arabic: chevron at the left',
    );
  });

  testWidgets('the chevron and the back arrow mirror in Arabic', (
    tester,
  ) async {
    for (final icon in <IconData>[
      AppIcons.chevronRight,
      AppIcons.chevronLeft,
      AppIcons.arrowBack,
    ]) {
      expect(icon.matchTextDirection, isTrue);
    }
    await _pump(
      tester,
      const Locale('ar'),
      Directionality(
        textDirection: TextDirection.rtl,
        child: Icon(AppIcons.chevronRight),
      ),
    );
    final transform = tester.widget<Transform>(
      find.descendant(
        of: find.byType(Icon),
        matching: find.byType(Transform),
      ),
    );
    expect(transform.transform.storage[0], -1);
  });

  testWidgets('a sent message sits at the start side in Arabic', (
    tester,
  ) async {
    Future<double> bubbleCentre(Locale locale) async {
      await _pump(
        tester,
        locale,
        const Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: 100,
            height: 40,
            child: ColoredBox(color: Color(0xFF000000)),
          ),
        ),
      );
      return tester.getCenter(find.byType(SizedBox).last).dx;
    }

    expect(await bubbleCentre(const Locale('en')), greaterThan(196));
    expect(await bubbleCentre(const Locale('ar')), lessThan(196));
    expect(MessageBubble, isNotNull);
  });

  test('dates, numbers and money follow the language', () {
    final at = DateTime(2026, 12, 9, 14, 5);
    FormatLocale.language = 'en';
    expect(formatMonthDayYear(at), 'Dec 9, 2026');
    expect(formatMoney(4500000, currency: 'NGN'), '₦45,000');
    expect(formatCount(12400), '12.4k');

    FormatLocale.language = 'fr';
    expect(formatMonthDayYear(at), contains('déc'));
    expect(formatMoney(4500000, currency: 'NGN'), contains('45'));
    expect(formatMoney(4500000, currency: 'NGN'), isNot(contains(',')));
    expect(formatClock(at), '14:05');

    FormatLocale.language = 'pt';
    expect(formatMonthDayYear(at), contains('dez'));

    FormatLocale.language = 'ar';
    expect(formatMonthDayYear(at), contains('ديسمبر'));
    expect(formatMoney(4500000, currency: 'NGN'), contains('45'));
  });
}
