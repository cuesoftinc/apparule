import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/features/auth/data/age_gate.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_picker.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Which Body Should We Show You? (R118): the optional step after the age
/// step. Woman, Man or the Unisex body; Skip records only that the step was
/// skipped, so the body stays unchosen and the first portrait asks Woman or
/// Man. Settings changes it later. Either button goes on to the feed.
class BodyChoiceScreen extends ConsumerStatefulWidget {
  const BodyChoiceScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<BodyChoiceScreen> createState() => _BodyChoiceScreenState();
}

class _BodyChoiceScreenState extends ConsumerState<BodyChoiceScreen> {
  BodyChoice? _choice;
  bool _saving = false;

  Future<void> _continue() async {
    final choice = _choice;
    if (choice == null || _saving) return;
    await _end(choice);
  }

  /// Records the answer, or the skip (null), which chooses no body; the step
  /// ends even when the write fails, and the choice can be made again in
  /// Settings.
  Future<void> _end(BodyChoice? choice) async {
    setState(() => _saving = true);
    try {
      if (choice == null) {
        await ref.read(profileRepositoryProvider).skipBodyStep();
      } else {
        await ref
            .read(settingsViewModelProvider.notifier)
            .setBodyChoice(choice, record: true);
      }
    } on Object {
      // Nothing more to do here.
    }
    ref.read(bodyGateProvider.notifier).done();
    if (!mounted) return;
    const HomeRoute().go(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final platform = AppPlatform.resolve(context, widget.platform);
    // Holds the account read while the step is open, so the save has it.
    ref.watch(settingsViewModelProvider);
    return AuthStepScaffold(
      header: AppHeader(platform: platform, title: l10n.bodyChoiceHeading),
      lead: AppPageLead(
        eyebrow: l10n.bodyChoiceEyebrow,
        subtitle: l10n.bodyChoiceSubtitle,
      ),
      body: BodyChoicePicker(
        selected: _choice,
        onChanged: _saving ? null : (value) => setState(() => _choice = value),
      ),
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Button(
            label: l10n.bodyChoiceContinue,
            expand: true,
            platform: platform,
            loading: _saving,
            onPressed: _choice == null ? null : () => unawaited(_continue()),
          ),
          Button(
            label: l10n.bodyChoiceSkip,
            kind: ButtonKind.ghost,
            expand: true,
            platform: platform,
            onPressed: _saving ? null : () => unawaited(_end(null)),
          ),
        ],
      ),
    );
  }
}
