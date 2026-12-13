import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// B7 sub-screen — Appearance: the theme (System, Light, Dark), the language
/// and the measurement set as flat choice rows under section heads. The
/// Figma Settings frame shows the Appearance row with its current value and
/// draws no frame for the page, so it takes the Settings row style.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);

    return AppScreen(
      surface: true,
      heading: l10n.appearanceTitle,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (PaneBack.close(context)) return;
        if (context.canPop()) {
          context.pop();
        } else {
          const SettingsRoute().go(context);
        }
      },
      body: switch (state) {
        AsyncData(:final value?) => _AppearanceBody(profile: value),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => Center(
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.settingsLoadFailedTitle,
            body: l10n.settingsLoadFailedBody,
            actionLabel: l10n.settingsLoadFailedRetry,
            onAction: () => ref.invalidate(settingsViewModelProvider),
          ),
        ),
        _ => const _AppearanceSkeleton(),
      },
    );
  }
}

class _AppearanceBody extends ConsumerWidget {
  const _AppearanceBody({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final themeMode = ref.watch(themeModeControllerProvider);
    final template = profile.measurementTemplate ?? MeasurementTemplate.women;

    void setTheme(ThemeMode mode) =>
        ref.read(themeModeControllerProvider.notifier).set(mode);

    final language = ref.watch(localeControllerProvider);

    // The pick is kept on the device and saved on the account, so what the
    // server writes (notifications, push, email) is in the same language;
    // the device language goes up as the language it resolves to.
    void setLanguage(String? code) {
      unawaited(ref.read(localeControllerProvider.notifier).set(code));
      unawaited(
        ref
            .read(profileRepositoryProvider)
            .setLanguage(code ?? deviceLanguageCode())
            .onError<Object>((_, _) {}),
      );
    }

    void setTemplate(MeasurementTemplate value) => unawaited(
      ref
          .read(settingsViewModelProvider.notifier)
          .setMeasurementTemplate(value),
    );

    List<List<Widget>> groupsFor({required bool stacked}) => <List<Widget>>[
      <Widget>[
        AppSectionHead(l10n.appearanceThemeSection),
        for (final (mode, label) in <(ThemeMode, String)>[
          (ThemeMode.system, l10n.settingsThemeSystem),
          (ThemeMode.light, l10n.settingsThemeLight),
          (ThemeMode.dark, l10n.settingsThemeDark),
        ])
          AppFlatRow.choice(
            title: label,
            selected: themeMode == mode,
            onSelect: () => setTheme(mode),
          ),
      ],
      <Widget>[
        AppSectionHead(l10n.appearanceLanguageSection, spaced: stacked),
        AppFlatRow.choice(
          title: l10n.settingsLanguageDevice,
          selected: language == null,
          onSelect: () => setLanguage(null),
        ),
        for (final code in appLanguageCodes)
          AppFlatRow.choice(
            title: languageEndonyms[code] ?? code,
            selected: language?.languageCode == code,
            onSelect: () => setLanguage(code),
          ),
      ],
      <Widget>[
        AppSectionHead(l10n.settingsMeasurementSet, spaced: stacked),
        for (final (value, label) in <(MeasurementTemplate, String)>[
          (MeasurementTemplate.women, l10n.manualTemplateWomenShort),
          (MeasurementTemplate.men, l10n.manualTemplateMenShort),
        ])
          AppFlatRow.choice(
            title: label,
            detail: value == MeasurementTemplate.women
                ? l10n.settingsMeasurementSetMeta
                : null,
            selected: template == value,
            onSelect: () => setTemplate(value),
          ),
      ],
    ];
    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: isYouWide(context)
          // An iPad window (C84): the three choices side by side as far as
          // they fit, each tick beside its label.
          ? <Widget>[
              LayoutBuilder(
                builder: (context, box) {
                  const minColumn = 260.0;
                  final stacked =
                      YouMetrics.columnsFor(
                        box.maxWidth,
                        min: YouMetrics.scaledMin(context, minColumn),
                      ) ==
                      1;
                  return YouColumns(
                    minColumn: minColumn,
                    gap: 0,
                    children: <Widget>[
                      for (final group in groupsFor(stacked: stacked))
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: group,
                        ),
                    ],
                  );
                },
              ),
            ]
          : <Widget>[for (final group in groupsFor(stacked: true)) ...group],
    );
  }
}

/// The loading drawing of the page: the heads and choice rows of
/// [_AppearanceBody], stacked on a phone and in columns on an iPad window.
class _AppearanceSkeleton extends StatelessWidget {
  const _AppearanceSkeleton();

  static List<List<AppFlatSkeletonItem>> _groups({required bool stacked}) =>
      <List<AppFlatSkeletonItem>>[
        <AppFlatSkeletonItem>[
          AppFlatSkeletonItem.head(),
          for (var i = 0; i < 3; i++)
            AppFlatSkeletonItem.row(icon: false, end: AppFlatSkeletonEnd.check),
        ],
        <AppFlatSkeletonItem>[
          AppFlatSkeletonItem.head(spaced: stacked),
          for (var i = 0; i < 1 + appLanguageCodes.length; i++)
            AppFlatSkeletonItem.row(icon: false, end: AppFlatSkeletonEnd.check),
        ],
        <AppFlatSkeletonItem>[
          AppFlatSkeletonItem.head(spaced: stacked),
          AppFlatSkeletonItem.row(
            icon: false,
            detail: true,
            end: AppFlatSkeletonEnd.check,
          ),
          AppFlatSkeletonItem.row(icon: false, end: AppFlatSkeletonEnd.check),
        ],
      ];

  @override
  Widget build(BuildContext context) {
    if (!isYouWide(context)) {
      return AppFlatListSkeleton(
        items: <AppFlatSkeletonItem>[
          for (final g in _groups(stacked: true)) ...g,
        ],
      );
    }
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: appScrollPadding(context, EdgeInsets.zero),
        children: <Widget>[
          LayoutBuilder(
            builder: (context, box) {
              const minColumn = 260.0;
              final stacked =
                  YouMetrics.columnsFor(
                    box.maxWidth,
                    min: YouMetrics.scaledMin(context, minColumn),
                  ) ==
                  1;
              return YouColumns(
                minColumn: minColumn,
                gap: 0,
                children: <Widget>[
                  for (final group in _groups(stacked: stacked))
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (final item in group) item.build(context),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
