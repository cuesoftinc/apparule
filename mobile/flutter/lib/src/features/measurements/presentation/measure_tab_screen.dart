import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/measurements/presentation/measure_loaded.dart';
import 'package:apparule/src/features/measurements/presentation/measure_skeleton.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

export 'package:apparule/src/features/measurements/presentation/measure_loaded.dart'
    show measureBodySurfaceProvider;

/// R6 and R13: the Measure tab, the home of the measurement vault. Once
/// someone has measured it is [MeasureLoaded]: the body standing on the page
/// with its views and the measurements in a sheet (a pane on an iPad).
/// Before that it is the vault's empty state with the capture options. Mounted
/// at `MeasureRoute` and by the tab bar.
class MeasureTabScreen extends ConsumerWidget {
  const MeasureTabScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vaultViewModelProvider);
    return Scaffold(
      backgroundColor: context.appColors.bgGround,
      body: switch (state) {
        AsyncData(:final value) when value.isEmpty => const SafeArea(
          child: _MeasureEmpty(),
        ),
        AsyncData(:final value) => MeasureLoaded(sessions: value),
        AsyncError() => const SafeArea(child: VaultLoadError(tab: true)),
        _ => const MeasureSkeleton(),
      },
    );
  }
}

class _MeasureEmpty extends ConsumerWidget {
  const _MeasureEmpty();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: <Widget>[
        AppHeader(title: context.l10n.measureTabTitle),
        Expanded(
          child: YouStatePicture(
            picture: YouStatePictures.body,
            child: EmptyStateBody(
              kind: EmptyStateKind.vault,
              title: context.l10n.measureEmptyTitle,
              body: context.l10n.measureEmptyBody,
              ctaLabel: context.l10n.measureNudgeAction,
              onCta: () => unawaited(showCaptureOptionsSheet(context, ref)),
            ),
          ),
        ),
      ],
    );
  }
}
