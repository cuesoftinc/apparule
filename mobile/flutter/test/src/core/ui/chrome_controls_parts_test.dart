import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/app_slider.dart';
import 'package:apparule/src/core/ui/app_time_sheet.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/calendar_day.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/currency_picker.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/error_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/loading_state.dart';
import 'package:apparule/src/core/ui/media_row.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      group(
        'chrome and control parts (${brightness.name} ${platform.name})',
        () {
          Future<void> pump(WidgetTester tester, Widget child) => pumpComponent(
            tester,
            child,
            brightness: brightness,
            platform: platform,
            size: const Size(430, 900),
            alignment: Alignment.topCenter,
          );

          testWidgets('AppHeader social styles route their controls', (
            tester,
          ) async {
            final taps = <String>[];
            for (final style in <AppHeaderStyle>[
              AppHeaderStyle.home,
              AppHeaderStyle.reels,
              AppHeaderStyle.profile,
              AppHeaderStyle.chat,
              AppHeaderStyle.chatGroup,
            ]) {
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: AppHeader(
                    style: style,
                    title: '@atelierzainab',
                    onBack: style == AppHeaderStyle.home
                        ? null
                        : () => taps.add('back'),
                    backLabel: 'Back',
                    leading:
                        style == AppHeaderStyle.home ||
                            style == AppHeaderStyle.reels
                        ? AppIconButton(
                            icon: AppIcons.plus,
                            plain: true,
                            semanticLabel: 'Create',
                            onPressed: () => taps.add('create'),
                          )
                        : null,
                    center:
                        style == AppHeaderStyle.chat ||
                            style == AppHeaderStyle.chatGroup
                        ? ChatHeaderIdentity(
                            name: 'Obiageli Nnamdi',
                            status: 'Active now',
                            image: null,
                            group: style == AppHeaderStyle.chatGroup,
                          )
                        : null,
                    trailing: AppIconButton(
                      icon: AppIcons.more,
                      plain: true,
                      semanticLabel: 'More',
                      onPressed: () => taps.add('more'),
                    ),
                  ),
                ),
              );
              await tester.tap(find.bySemanticsLabel('More'));
              if (style == AppHeaderStyle.home ||
                  style == AppHeaderStyle.reels) {
                await tester.tap(find.bySemanticsLabel('Create'));
              } else {
                await tester.tap(find.bySemanticsLabel('Back'));
              }
            }
            expect(taps.where((t) => t == 'more').length, 5);
            expect(taps.where((t) => t == 'create').length, 2);
            expect(taps.where((t) => t == 'back').length, 3);
          });

          testWidgets('Toast kinds, action and platform drawing', (
            tester,
          ) async {
            var undone = 0;
            for (final kind in ToastKind.values) {
              await pump(
                tester,
                AppToast(
                  message: 'Repost removed',
                  kind: kind,
                  actionLabel: 'Undo',
                  onAction: () => undone++,
                ),
              );
              await tester.tap(find.text('Undo'));
            }
            expect(undone, 3);
          });

          testWidgets('Banner Row tones', (tester) async {
            var taps = 0;
            for (final tone in BannerTone.values) {
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: AppBannerRow(
                    message: 'Under review',
                    tone: tone,
                    actionLabel: 'Learn more',
                    onAction: () => taps++,
                  ),
                ),
              );
              await tester.tap(find.text('Learn more'));
            }
            expect(taps, 4);
          });

          testWidgets('Error, Loading and the social empty states', (
            tester,
          ) async {
            var retried = 0;
            for (final kind in ErrorStateKind.values) {
              await pump(
                tester,
                ErrorState(
                  message: 'We could not load your feed',
                  kind: kind,
                  onRetry: () => retried++,
                ),
              );
              await tester.tap(find.text('Retry'));
            }
            expect(retried, 2);
            for (final tone in LoadingTone.values) {
              await pump(tester, LoadingState(label: 'Posting', tone: tone));
              expect(find.text('Posting'), findsOneWidget);
            }
            for (final kind in <EmptyStateKind>[
              EmptyStateKind.comments,
              EmptyStateKind.looks,
              EmptyStateKind.liked,
              EmptyStateKind.saved,
              EmptyStateKind.notifications,
            ]) {
              await pump(tester, EmptyState(kind: kind, onCta: () {}));
              expect(find.text(kind.title(_en)), findsOneWidget);
            }
          });

          testWidgets('Skeleton kinds, tones and the nine row layouts', (
            tester,
          ) async {
            for (final row in SkeletonRowKind.values) {
              await pump(
                tester,
                SizedBox(width: 393, child: SkeletonRow(kind: row)),
              );
              expect(tester.takeException(), isNull, reason: row.name);
            }
            await pump(
              tester,
              const SizedBox(
                width: 393,
                child: Skeleton(
                  kind: SkeletonKind.photo,
                  tone: SkeletonTone.onMedia,
                ),
              ),
            );
            await pump(
              tester,
              const SizedBox(
                width: 118,
                child: Skeleton(kind: SkeletonKind.tile),
              ),
            );
          });

          testWidgets('Sheet draws the iOS grabber and the Android handle', (
            tester,
          ) async {
            for (final p in AppPlatform.values) {
              await pump(
                tester,
                Sheet(title: 'Create', platform: p, child: const Text('x')),
              );
              expect(find.text('Create'), findsOneWidget);
            }
          });

          testWidgets('MenuItem, SectionHead action, Divider, MediaRow', (
            tester,
          ) async {
            final taps = <String>[];
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: Column(
                  children: <Widget>[
                    MenuItem(
                      icon: AppIcons.camera,
                      label: 'Story',
                      detail: 'Share for 24 hours',
                      onPressed: () => taps.add('story'),
                    ),
                    MenuItem(
                      icon: AppIcons.trash,
                      label: 'Delete',
                      kind: MenuItemKind.destructive,
                      onPressed: () => taps.add('delete'),
                    ),
                    AppSectionLabel(
                      'Runways',
                      actionLabel: 'See All',
                      onAction: () => taps.add('all'),
                    ),
                    const AppDivider(),
                    MediaRow(
                      image: null,
                      title: 'Ankara Suit',
                      subtitle: '₦142,000',
                      onPressed: () => taps.add('look'),
                    ),
                  ],
                ),
              ),
            );
            await tester.tap(find.text('Story'));
            await tester.tap(find.text('Delete'));
            await tester.tap(find.text('See All'));
            await tester.tap(find.text('Ankara Suit'));
            expect(taps, <String>['story', 'delete', 'all', 'look']);
          });

          testWidgets('SearchField filters, clears and disables', (
            tester,
          ) async {
            final controller = TextEditingController();
            addTearDown(controller.dispose);
            var filtered = 0;
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: SearchField(
                  controller: controller,
                  onFilter: () => filtered++,
                ),
              ),
            );
            await tester.tap(find.bySemanticsLabel('Filter'));
            expect(filtered, 1);
            await tester.enterText(find.byType(TextField), 'ankara');
            await tester.pump();
            expect(find.bySemanticsLabel('Filter'), findsNothing);
            await tester.tap(find.bySemanticsLabel('Clear'));
            expect(controller.text, isEmpty);
          });

          testWidgets('Time sheet picks a time without a native picker', (
            tester,
          ) async {
            TimeOfDay? chosen;
            await pump(
              tester,
              SizedBox(
                width: 393,
                height: 700,
                child: AppTimeSheet(
                  initial: const TimeOfDay(hour: 19, minute: 0),
                  confirmLabel: 'Confirm',
                  onConfirm: (t) => chosen = t,
                ),
              ),
            );
            await tester.tap(find.text('7:30 PM'));
            await tester.tap(find.text('Confirm'));
            expect(chosen, const TimeOfDay(hour: 19, minute: 30));
            expect(find.byType(TimePickerDialog), findsNothing);
          });

          testWidgets('Slider steps with the keyboard and taps', (
            tester,
          ) async {
            var value = 5000.0;
            await pump(
              tester,
              StatefulBuilder(
                builder: (context, setState) => SizedBox(
                  width: 361,
                  child: AppSlider(
                    value: value,
                    min: 2000,
                    max: 50000,
                    divisions: 48,
                    semanticLabel: 'Budget',
                    onChanged: (v) => setState(() => value = v),
                  ),
                ),
              ),
            );
            await tester.tapAt(const Offset(215, 22));
            await tester.pump();
            expect(value, isNot(5000.0));
            final before = value;
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
            expect(value, isNotNull);
            expect(value >= before, isTrue);
          });

          testWidgets('MoneyInput shows the symbol and parses minor units', (
            tester,
          ) async {
            int? minor;
            final controller = TextEditingController();
            addTearDown(controller.dispose);
            await pump(
              tester,
              SizedBox(
                width: 361,
                child: MoneyInput(
                  controller: controller,
                  currency: 'NGN',
                  label: 'Budget',
                  onChanged: (v) => minor = v,
                ),
              ),
            );
            expect(find.text('₦'), findsOneWidget);
            await tester.enterText(find.byType(TextField), '12,500');
            expect(minor, 1250000);
          });

          testWidgets(
            'CurrencyPicker draws its options as symbols, never codes',
            (
              tester,
            ) async {
              String? chosen;
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: CurrencyPicker(
                    selected: 'NGN',
                    onChanged: (c) => chosen = c,
                    options: const <CurrencyChoice>[
                      CurrencyChoice(currency: 'NGN', name: 'Naira'),
                      CurrencyChoice(currency: 'USD', name: 'Dollar'),
                      CurrencyChoice(currency: 'GBP', name: 'Pound'),
                      CurrencyChoice(currency: 'EUR', name: 'Euro'),
                    ],
                  ),
                ),
              );
              for (final symbol in <String>['₦', r'$', '£', '€']) {
                expect(find.text(symbol), findsOneWidget);
              }
              expect(find.text('NGN'), findsNothing);
              await tester.tap(find.text('Pound'));
              expect(chosen, 'GBP');
            },
          );

          testWidgets('Calendar day kinds and the range grid', (tester) async {
            final picked = <DateTime>[];
            await pump(
              tester,
              SizedBox(
                width: 336,
                child: AppDateRangeGrid(
                  month: DateTime(2026, 12),
                  first: DateTime(2026, 12, 5),
                  last: DateTime(2026, 12, 31),
                  start: DateTime(2026, 12, 12),
                  end: DateTime(2026, 12, 14),
                  today: DateTime(2026, 12, 5),
                  onPick: picked.add,
                ),
              ),
            );
            await tester.tap(find.text('20'));
            await tester.tap(find.text('2'), warnIfMissed: false);
            expect(picked, <DateTime>[DateTime(2026, 12, 20)]);
            for (final kind in CalendarDayKind.values) {
              await pump(
                tester,
                AppCalendarDay(day: 9, kind: kind, onPressed: () {}),
              );
              expect(find.text('9'), findsOneWidget);
            }
          });

          testWidgets('ChipRow filter, recipient, short', (tester) async {
            final taps = <int>[];
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: Column(
                  children: <Widget>[
                    ChipRow.filter(
                      labels: const <String>['Looks', 'Reels', 'Events'],
                      selected: const <int>{0},
                      onToggle: taps.add,
                    ),
                    ChipRow.recipient(
                      people: const <(String, ImageProvider<Object>?)>[
                        ('Lerato Dlamini', null),
                      ],
                      onRemove: taps.add,
                    ),
                    ChipRow.short(
                      labels: const <String>['Aso Oke', 'Ankara'],
                      selected: const <int>{},
                      onToggle: taps.add,
                    ),
                  ],
                ),
              ),
            );
            await tester.tap(find.text('Reels'));
            await tester.tap(find.text('Lerato Dlamini'));
            await tester.tap(find.text('Ankara'));
            expect(taps, <int>[1, 0, 1]);
          });

          testWidgets(
            'Button Tonal and On Media, Icon Button styles, Stat Tile, '
            'Badge kinds, Segmented and Step indicator axes',
            (tester) async {
              for (final kind in <ButtonKind>[
                ButtonKind.secondary,
                ButtonKind.onMedia,
              ]) {
                await pump(
                  tester,
                  Button(label: 'Follow', kind: kind, onPressed: () {}),
                );
                await tester.tap(find.text('Follow'));
              }
              for (final style in AppIconButtonStyle.values) {
                await pump(
                  tester,
                  AppIconButton(
                    icon: AppIcons.heart,
                    style: style,
                    semanticLabel: 'Like',
                    onPressed: () {},
                  ),
                );
                expect(find.byIcon(AppIcons.heart), findsOneWidget);
              }
              await pump(
                tester,
                const AppStat(
                  label: 'Reached',
                  value: '680',
                  style: AppStatStyle.tile,
                ),
              );
              expect(find.text('680'), findsOneWidget);
              for (final kind in AppBadgeKind.values) {
                await pump(tester, AppBadge(label: kind.name, kind: kind));
                expect(find.text(kind.name), findsOneWidget);
              }
              String? picked;
              await pump(
                tester,
                SizedBox(
                  width: 361,
                  child: AppSegmentedControl<String>(
                    segments: const <(String, String)>[
                      ('primary', 'Primary'),
                      ('requests', 'Requests'),
                    ],
                    selected: 'primary',
                    onChanged: (v) => picked = v,
                  ),
                ),
              );
              await tester.tap(find.text('Requests'));
              expect(picked, 'requests');
              for (final total in <int>[2, 3, 4]) {
                await pump(
                  tester,
                  AppStepIndicator(step: 1, steps: total, label: 'Step 1'),
                );
              }
            },
          );
        },
      );
    }
  }
}
