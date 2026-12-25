import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_picker.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// B7 sub-screen (R118): the body the 3D models show, the same choice the
/// onboarding step asks, and under it the Hair and Skin row (the look sheet).
/// Measure, Try On and the Vault read the new body at once.
class BodySettingsScreen extends ConsumerWidget {
  const BodySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(settingsViewModelProvider);
    return AppScreen(
      surface: true,
      heading: l10n.settingsBodyTitle,
      subtitle: l10n.bodyChoiceSubtitle,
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
        AsyncData(:final value?) => _Body(profile: value),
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
        _ => Builder(
          builder: (context) => SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: appScrollPadding(
              context,
              const EdgeInsets.all(AppSpaceTokens.s16),
            ),
            child: const BodyChoicePickerSkeleton(),
          ),
        ),
      },
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SingleChildScrollView(
    padding: appScrollPadding(
      context,
      const EdgeInsets.all(AppSpaceTokens.s16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        BodyChoicePicker(
          selected: profile.bodyChoice,
          onChanged: (choice) => unawaited(_save(ref, choice)),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        // Hair and skin tone: what the body of the 3D models wears.
        const BodyLookRow(),
      ],
    ),
  );

  /// The view model puts the tick back when the save fails, which is all the
  /// page says about it.
  Future<void> _save(WidgetRef ref, BodyChoice choice) async {
    try {
      await ref.read(settingsViewModelProvider.notifier).setBodyChoice(choice);
    } on Object {
      return;
    }
  }
}
