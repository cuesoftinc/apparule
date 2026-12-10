import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/error_state.dart';
import 'package:apparule/src/core/ui/loading_state.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/transaction_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/pump_app.dart';

const Locale _ar = Locale('ar');

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('the tab bar names its tabs in Arabic', (tester) async {
    _phone(tester);
    final handle = tester.ensureSemantics();
    for (final platform in AppPlatform.values) {
      await tester.pumpApp(
        AppTabBar(
          active: AppTab.home,
          platform: platform,
          onSelect: (_) {},
        ),
        locale: _ar,
      );
      for (final english in <String>[
        'Home',
        'Discover',
        'Measure',
        'Reels',
        'You',
      ]) {
        expect(find.bySemanticsLabel(english), findsNothing, reason: english);
      }
      for (final arabic in <String>[
        'الرئيسية',
        'اكتشف',
        'قياس',
        'ريلز',
        'أنت',
      ]) {
        expect(find.bySemanticsLabel(arabic), findsOneWidget, reason: arabic);
      }
    }
    handle.dispose();
  });

  testWidgets('the side rail names its items in Arabic', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final handle = tester.ensureSemantics();
    await tester.pumpApp(
      Row(
        children: <Widget>[
          AppSideRail(
            active: AdaptiveDestination.home,
            platform: AppPlatform.android,
            messagesUnread: true,
            onSelect: (_) {},
          ),
        ],
      ),
      locale: _ar,
    );
    for (final english in <String>[
      'Home',
      'Reels',
      'Messages',
      'Discover',
      'Measure',
      'Notifications',
      'Create',
      'You',
    ]) {
      expect(find.text(english), findsNothing, reason: english);
      expect(find.bySemanticsLabel(english), findsNothing, reason: english);
    }
    for (final arabic in <String>[
      'الرئيسية',
      'ريلز',
      'الرسائل',
      'اكتشف',
      'قياس',
      'الإشعارات',
      'إنشاء',
      'أنت',
    ]) {
      expect(find.text(arabic), findsOneWidget, reason: arabic);
    }
    expect(find.bySemanticsLabel('Messages'), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('الرسائل')).value,
      'غير مقروء',
    );
    handle.dispose();
  });

  testWidgets('empty states speak Arabic', (tester) async {
    _phone(tester);
    const copy = <EmptyStateKind, List<String>>{
      EmptyStateKind.orders: <String>[
        'لا توجد طلبات بعد',
        'اطلب إطلالة من مصمم لتبدأ طلبك الأول.',
        'تصفح المصممين',
      ],
      EmptyStateKind.earningsLedgerUnpaid: <String>[
        'لا يوجد نشاط بعد',
        'هذا الحساب لا يستقبل طلبات، لذلك لن تظهر هنا مدفوعات أو مبالغ '
            'محجوزة.',
      ],
      EmptyStateKind.cameraPermission: <String>[
        'الوصول إلى الكاميرا متوقف',
        'فعّله من الإعدادات للقياس تلقائيًا.',
        'فتح الإعدادات',
        'الإدخال يدويًا بدلًا من ذلك',
      ],
      EmptyStateKind.adsMinor: <String>[
        'الإعلانات غير متاحة لحسابك',
        'الإعلانات مخصصة للحسابات التي يبلغ عمر أصحابها 18 عامًا فأكثر.',
      ],
      EmptyStateKind.orderUnavailable: <String>[
        'لا يمكنك عرض هذا الطلب',
        'يمكن للمشتري والمصمم فقط رؤية الطلب.',
        'العودة إلى الطلبات',
      ],
    };
    const english = <String>[
      'No orders yet',
      'Request an outfit from a designer to start your first order.',
      'Browse Designers',
      'No activity yet',
      'Camera access is off',
      'Open Settings',
      'Enter manually instead',
      'Ads aren’t available for your account',
      'You can’t view this order',
      'Back to Orders',
    ];
    for (final MapEntry(key: kind, value: words) in copy.entries) {
      await tester.pumpApp(
        EmptyStateBody(kind: kind, onCta: () {}, onSecondaryCta: () {}),
        locale: _ar,
      );
      for (final word in words) {
        expect(find.text(word), findsOneWidget, reason: '${kind.name}: $word');
      }
      for (final word in english) {
        expect(find.text(word), findsNothing, reason: word);
      }
    }
  });

  testWidgets('status pills speak Arabic', (tester) async {
    await tester.pumpApp(
      Column(
        children: <Widget>[
          for (final status in StatusPillValue.values)
            StatusPill(status: status),
        ],
      ),
      locale: _ar,
    );
    for (final english in <String>[
      'Requested',
      'Quoted',
      'Paid',
      'In Progress',
      'Shipped',
      'Delivered',
      'Refunded',
      'Declined',
      'Disputed',
      'Cancelled',
      'Fresh',
      'Aging',
      'Stale',
    ]) {
      expect(find.text(english), findsNothing, reason: english);
    }
    for (final arabic in <String>[
      'تم الطلب',
      'تم تقديم عرض سعر',
      'مدفوع',
      'قيد التنفيذ',
      'تم الشحن',
      'تم التسليم',
      'تم الاسترداد',
      'مرفوض',
      'قيد النزاع',
      'ملغى',
      'حديث',
      'يتقادم',
      'قديم',
    ]) {
      expect(find.text(arabic), findsOneWidget, reason: arabic);
    }
  });

  testWidgets('the error and loading states speak Arabic', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpApp(
      Column(
        children: <Widget>[
          ErrorState(message: 'x', onRetry: () {}),
          const SizedBox(height: 120, child: LoadingState()),
        ],
      ),
      locale: _ar,
      reducedMotion: true,
    );
    expect(find.text('Retry'), findsNothing);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsNothing);
    expect(find.bySemanticsLabel('جارٍ التحميل'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the profile tabs name themselves in Arabic', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpApp(
      ProfileTabs(selected: ProfileTab.looks, onSelect: (_) {}),
      locale: _ar,
    );
    for (final english in <String>[
      'Looks',
      'Reels',
      'Reposts',
      'Tagged',
      'Shop',
    ]) {
      expect(find.bySemanticsLabel(english), findsNothing, reason: english);
    }
    for (final arabic in <String>[
      'الإطلالات',
      'ريلز',
      'إعادات النشر',
      'الموسوم',
      'المتجر',
    ]) {
      expect(find.bySemanticsLabel(arabic), findsOneWidget, reason: arabic);
    }
    handle.dispose();
  });

  testWidgets('the small parts speak Arabic', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpApp(
      Column(
        children: <Widget>[
          SearchField(controller: TextEditingController(), onFilter: () {}),
          const SponsoredChip(),
          const TransactionRow(
            kind: TransactionKind.escrowFrozen,
            amountCents: 1000,
            currency: 'NGN',
          ),
        ],
      ),
      locale: _ar,
    );
    expect(find.bySemanticsLabel('Filter'), findsNothing);
    expect(find.bySemanticsLabel('تصفية'), findsOneWidget);
    expect(find.text('Sponsored'), findsNothing);
    expect(find.text('ممول'), findsOneWidget);
    expect(find.text('Frozen During a Dispute'), findsNothing);
    expect(find.text('مجمّد أثناء نزاع'), findsOneWidget);
    handle.dispose();
  });
}
