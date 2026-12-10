import 'dart:async';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Image;

import '../../helpers/boot_app.dart';
import '../features/ads/ads_screens_test.dart' show open;

/// Boots the designer on [path], then switches the app to Arabic.
Future<void> openArabic(WidgetTester tester, String path) async {
  await open(tester, '/ads');
  unawaited(
    ProviderScope.containerOf(
      tester.element(find.byType(ApparuleApp)),
    ).read(localeControllerProvider.notifier).set('ar'),
  );
  await tester.pumpAndSettle();
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => FormatLocale.language = 'en');

  testWidgets('Ads Manager reads in Arabic', (tester) async {
    await openArabic(tester, '/ads');
    expect(find.text('Your Campaigns'), findsNothing);
    expect(find.text('Receipts'), findsNothing);
    expect(find.text('New Campaign'), findsNothing);
    expect(find.text('Last 30 Days'), findsNothing);
    expect(find.text('All'), findsNothing);
    expect(find.text('Scheduled'), findsNothing);
    expect(find.text('Ended'), findsNothing);
    expect(find.textContaining(' of ₦'), findsNothing);
    expect(find.text('حملاتك'), findsOneWidget);
    expect(find.text('الإيصالات'), findsOneWidget);
    expect(find.text('حملة جديدة'), findsOneWidget);
    expect(find.text('آخر 30 يومًا'), findsOneWidget);
    expect(find.text('الكل'), findsOneWidget);
    expect(find.text('نشطة'), findsWidgets);
    expect(find.textContaining(' من ₦'), findsWidgets);
  });

  testWidgets('the create flow reads in Arabic from the first step', (
    tester,
  ) async {
    await openArabic(tester, '/ads/new');
    expect(find.text('Choose What to Promote'), findsNothing);
    expect(find.text('People see it labelled Sponsored.'), findsNothing);
    expect(find.text('New Campaign'), findsNothing);
    expect(find.text('Continue'), findsNothing);
    expect(find.textContaining('Step 1 of 4'), findsNothing);
    expect(find.text('اختر ما تريد ترويجه'), findsOneWidget);
    expect(find.text('يراه الناس مُعلَّمًا بأنه ممول.'), findsOneWidget);
    expect(find.text('حملة جديدة'), findsOneWidget);
    expect(find.text('متابعة'), findsOneWidget);
    expect(find.textContaining('الخطوة 1 من 4'), findsOneWidget);
    expect(find.textContaining('المحتوى الإعلاني'), findsOneWidget);
    expect(find.text('Ankara wrap dress, made to measure'), findsNothing);

    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();

    expect(find.text('Who Should See It'), findsNothing);
    expect(find.text('Age Range'), findsNothing);
    expect(find.text('18 and over'), findsNothing);
    expect(find.text('Interests'), findsNothing);
    expect(find.text('Ankara'), findsNothing);
    expect(find.text('من يجب أن يراه'), findsOneWidget);
    expect(find.text('الفئة العمرية'), findsOneWidget);
    expect(find.text('18 فأكثر'), findsOneWidget);
    expect(find.text('الاهتمامات'), findsOneWidget);
    expect(find.text('أنكارا'), findsOneWidget);
    expect(find.textContaining('people can see this'), findsNothing);

    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();

    expect(find.text('Set Budget and Dates'), findsNothing);
    expect(find.textContaining('Minimum'), findsNothing);
    expect(find.text('حدّد الميزانية والتواريخ'), findsOneWidget);
    expect(find.textContaining('الحد الأدنى'), findsOneWidget);
    expect(find.text('نايرا (₦)'), findsOneWidget);
  });

  testWidgets('Campaign Detail reads in Arabic', (tester) async {
    await openArabic(tester, '/ads/cmp-adaora-mermaid');
    expect(find.text('Campaign Detail'), findsNothing);
    expect(find.text('Add Budget'), findsNothing);
    expect(find.text('Pause Campaign'), findsNothing);
    expect(find.text('Details'), findsNothing);
    expect(find.textContaining(' spent'), findsNothing);
    expect(find.textContaining('Feed'), findsNothing);
    expect(find.text('تفاصيل الحملة'), findsOneWidget);
    expect(find.text('إضافة ميزانية'), findsOneWidget);
    expect(find.text('إيقاف الحملة مؤقتًا'), findsOneWidget);
    expect(find.text('التفاصيل'), findsOneWidget);
    expect(find.textContaining('أُنفق'), findsWidgets);
  });

  testWidgets('End Campaign reads in Arabic', (tester) async {
    await openArabic(tester, '/ads/cmp-adaora-mermaid/end');
    expect(find.text('End Campaign'), findsNothing);
    expect(find.text('If You End It'), findsNothing);
    expect(find.text('Your ad stops showing right away'), findsNothing);
    expect(find.textContaining('is refunded'), findsNothing);
    expect(find.text('You cannot restart an ended campaign'), findsNothing);
    expect(find.text('Results stay in your ads manager'), findsNothing);
    expect(find.text('إنهاء الحملة'), findsWidgets);
    expect(find.text('إذا أنهيتها'), findsOneWidget);
    expect(find.text('يتوقف إعلانك عن الظهور فورًا'), findsOneWidget);
    expect(find.textContaining('إلى وسيلة الدفع الأصلية'), findsOneWidget);
    expect(find.text('لا يمكنك إعادة تشغيل حملة منتهية'), findsOneWidget);
    expect(find.text('تبقى النتائج في مدير إعلاناتك'), findsOneWidget);
  });
}
