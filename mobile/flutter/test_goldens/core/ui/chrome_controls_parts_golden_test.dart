import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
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
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/platform_golden.dart';

Widget _headerOf(AppHeaderStyle style) => AppHeader(
  style: style,
  title: '@atelierzainab',
  onBack: style == AppHeaderStyle.home || style == AppHeaderStyle.reels
      ? null
      : () {},
  backLabel: 'Back',
  leading: style == AppHeaderStyle.home || style == AppHeaderStyle.reels
      ? AppIconButton(
          icon: AppIcons.plus,
          plain: true,
          semanticLabel: 'Create',
          onPressed: () {},
        )
      : null,
  center: style == AppHeaderStyle.chat || style == AppHeaderStyle.chatGroup
      ? ChatHeaderIdentity(
          name: 'Obiageli Nnamdi',
          status: style == AppHeaderStyle.chat ? 'Active now' : '4 members',
          image: null,
          group: style == AppHeaderStyle.chatGroup,
        )
      : style == AppHeaderStyle.home
      ? const Text('apparule')
      : null,
  trailing: AppIconButton(
    icon: style == AppHeaderStyle.home ? AppIcons.bell : AppIcons.more,
    plain: true,
    semanticLabel: 'More',
    onPressed: () {},
  ),
);

/// Header styles (18:223), Toast (284:2036), Banner Row (700:4373), Error,
/// Loading and Empty States, Skeleton Rows (529:3953), Sheet (platform
/// handle), Menu Item (284:1864), Section Head, Divider, Media Row, Search
/// Field (278:1432), Time Picker, Slider, Money Input, Currency Picker,
/// Calendar Day, Chip Row, Button Tonal and On Media, Icon Button styles,
/// Stat Tile, Badge kinds, Segmented Control. Light and Dark, iOS and
/// Android.
void main() {
  platformGoldenTest(
    'Header styles',
    fileName: 'header_social',
    scenarios: <String, Widget Function()>{
      for (final style in <AppHeaderStyle>[
        AppHeaderStyle.home,
        AppHeaderStyle.profile,
        AppHeaderStyle.chat,
        AppHeaderStyle.chatGroup,
      ])
        style.name: () => _headerOf(style),
      'reels': () => GoldenMediaBackdrop(
        width: 393,
        child: _headerOf(AppHeaderStyle.reels),
      ),
    },
  );

  platformGoldenTest(
    'Toast, banner, states',
    fileName: 'toast_banner_states',
    scenarios: <String, Widget Function()>{
      for (final kind in ToastKind.values)
        'toast ${kind.name}': () => AppToast(
          message: 'Repost removed',
          kind: kind,
          actionLabel: 'Undo',
          onAction: () {},
        ),
      for (final tone in BannerTone.values)
        'banner ${tone.name}': () => AppBannerRow(
          message: 'This post is under review',
          tone: tone,
          actionLabel: 'Learn more',
          onAction: () {},
        ),
      'error': () => SizedBox(
        height: 220,
        child: ErrorState(
          message: 'We could not load your feed',
          onRetry: () {},
        ),
      ),
      'offline': () => SizedBox(
        height: 220,
        child: ErrorState(
          message: 'You are offline',
          kind: ErrorStateKind.offline,
          onRetry: () {},
        ),
      ),
      'loading': () =>
          const SizedBox(height: 120, child: LoadingState(label: 'Posting')),
      'loading on media': () => const GoldenMediaBackdrop(
        height: 120,
        child: LoadingState(label: 'Posting', tone: LoadingTone.onMedia),
      ),
      'empty comments': () => const SizedBox(
        height: 320,
        child: EmptyState(kind: EmptyStateKind.comments),
      ),
      'empty orders': () => SizedBox(
        height: 320,
        child: EmptyState(kind: EmptyStateKind.orders, onCta: () {}),
      ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Skeleton rows',
    fileName: 'skeleton_rows',
    scenarios: <String, Widget Function()>{
      for (final kind in SkeletonRowKind.values)
        kind.name: () => SkeletonRow(kind: kind),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Menu, search, lists',
    fileName: 'menu_search_lists',
    scenarios: <String, Widget Function()>{
      'sheet': () => SizedBox(
        height: 300,
        child: Sheet(
          title: 'Create',
          onClose: () {},
          child: Column(
            children: <Widget>[
              MenuItem(icon: AppIcons.camera, label: 'Story', onPressed: () {}),
              MenuItem(
                icon: AppIcons.trash,
                label: 'Delete',
                kind: MenuItemKind.destructive,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
      'section head': () =>
          AppSectionLabel('Runways', actionLabel: 'See All', onAction: () {}),
      'divider + media row': () => Column(
        children: <Widget>[
          const AppDivider(),
          MediaRow(
            image: null,
            title: 'Ankara Suit',
            subtitle: '₦142,000',
            onPressed: () {},
          ),
        ],
      ),
      'search': () =>
          SearchField(controller: TextEditingController(), onFilter: () {}),
      'search filled': () =>
          SearchField(controller: TextEditingController(text: 'ankara')),
      'search disabled': () =>
          SearchField(controller: TextEditingController(), enabled: false),
      'segmented': () => AppSegmentedControl<String>(
        segments: const <(String, String)>[
          ('primary', 'Primary'),
          ('requests', 'Requests'),
        ],
        selected: 'primary',
        onChanged: (_) {},
      ),
      'chips': () => ChipRow.filter(
        labels: const <String>['Looks', 'Reels', 'Events'],
        selected: const <int>{0},
        onToggle: (_) {},
      ),
      'recipients': () => ChipRow.recipient(
        people: const <(String, ImageProvider<Object>?)>[
          ('Lerato Dlamini', null),
          ('Chinedu', null),
        ],
        onRemove: (_) {},
      ),
    },
    pumpBeforeTest: pumpFrame,
  );

  platformGoldenTest(
    'Pickers, inputs, buttons',
    fileName: 'pickers_inputs_buttons',
    scenarios: <String, Widget Function()>{
      'time': () => SizedBox(
        height: 420,
        child: AppTimeSheet(
          initial: const TimeOfDay(hour: 19, minute: 0),
          confirmLabel: 'Confirm',
          onConfirm: (_) {},
        ),
      ),
      'date range': () => SizedBox(
        height: 330,
        child: AppDateRangeGrid(
          month: DateTime(2026, 12),
          first: DateTime(2026, 12, 5),
          last: DateTime(2026, 12, 31),
          start: DateTime(2026, 12, 12),
          end: DateTime(2026, 12, 14),
          today: DateTime(2026, 12, 5),
          onPick: (_) {},
        ),
      ),
      'calendar days': () => Wrap(
        children: <Widget>[
          for (final kind in CalendarDayKind.values)
            AppCalendarDay(day: 9, kind: kind, onPressed: () {}),
        ],
      ),
      'slider': () => SizedBox(
        height: 44,
        child: AppSlider(
          value: 12500,
          min: 2000,
          max: 50000,
          divisions: 48,
          semanticLabel: 'Budget',
          onChanged: (_) {},
        ),
      ),
      'money': () => MoneyInput(
        controller: TextEditingController(text: '12,500'),
        currency: 'NGN',
        label: 'Budget',
      ),
      'currency': () => CurrencyPicker(
        selected: 'GBP', // the chosen currency
        onChanged: (_) {},
        options: const <CurrencyChoice>[
          CurrencyChoice(currency: 'NGN', name: 'Naira'),
          CurrencyChoice(currency: 'USD', name: 'Dollar'),
          CurrencyChoice(currency: 'GBP', name: 'Pound'),
          CurrencyChoice(currency: 'EUR', name: 'Euro'),
        ],
      ),
      'buttons': () => Wrap(
        spacing: 8,
        children: <Widget>[
          Button(label: 'Tonal', kind: ButtonKind.secondary, onPressed: () {}),
          GoldenMediaBackdrop(
            width: 140,
            child: Button(
              label: 'On Media',
              kind: ButtonKind.onMedia,
              onPressed: () {},
            ),
          ),
        ],
      ),
      'icon buttons': () => GoldenMediaBackdrop(
        child: Row(
          children: <Widget>[
            for (final style in AppIconButtonStyle.values)
              AppIconButton(
                icon: AppIcons.heart,
                style: style,
                semanticLabel: 'Like',
                onPressed: () {},
              ),
          ],
        ),
      ),
      'stat tile': () => const Row(
        children: <Widget>[
          AppStat(label: 'Reached', value: '680', style: AppStatStyle.tile),
          SizedBox(width: 8),
          AppStat(label: 'Clicks', value: '40', style: AppStatStyle.tile),
        ],
      ),
      'badges': () => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: <Widget>[
          for (final kind in AppBadgeKind.values)
            AppBadge(label: kind.name, kind: kind),
        ],
      ),
    },
    pumpBeforeTest: pumpFrame,
  );
}
