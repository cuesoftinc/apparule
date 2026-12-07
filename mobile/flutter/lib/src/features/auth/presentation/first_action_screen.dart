import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/first_action_flag.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// C1b — the post-signup interstitial (pages.md C1b; no Figma frame, so it
/// is drawn from the sign-in frames' parts): "Take your first measurement"
/// (→ C6) or "Explore outfits" (→ C3), skippable. The router's auth redirect
/// hands a FIRST sign-in off here (flows/auth.md §3 → pages.md C1); any exit
/// flips the persisted flag so later sign-ins go straight home.
class FirstActionScreen extends ConsumerWidget {
  const FirstActionScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  /// First name from the Google-asserted profile ("Temitope Adeyemi" →
  /// "Temitope"); the bare username fallback keeps the greeting personal
  /// even when the profile carries no display name.
  static String _firstName(String? displayName) {
    final name = displayName?.trim() ?? '';
    if (name.isEmpty) return '';
    return name.split(RegExp(r'\s+')).first;
  }

  Future<void> _leave(
    BuildContext context,
    WidgetRef ref,
    void Function(BuildContext context) navigate,
  ) async {
    await ref.read(firstActionFlagProvider.notifier).markSeen();
    if (context.mounted) navigate(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final resolved = AppPlatform.resolve(context, platform);
    final session = ref.watch(authSessionProvider).value;
    final name = _firstName(session?.displayName);

    Widget option({required Button button, required String meta}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        button,
        Text(
          meta,
          textAlign: TextAlign.center,
          style: typography.caption.copyWith(color: colors.textSecondary),
        ),
      ],
    );

    return AuthStepScaffold(
      header: AppHeader(platform: resolved, title: l10n.firstActionTitle(name)),
      lead: AppPageLead(eyebrow: l10n.firstActionSubtitle),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s20,
        children: <Widget>[
          option(
            button: Button(
              label: l10n.firstActionMeasure,
              icon: LucideIcons.camera,
              expand: true,
              platform: resolved,
              // → C6: the capture entry gesture (guide on first run).
              // Interstitial exits always `go()` first (D72 — the audit's
              // CLASS 7 convention): backing out of capture must land on
              // home, never on the already-dismissed C1b.
              onPressed: () => _leave(context, ref, (context) {
                const HomeRoute().go(context);
                unawaited(launchCaptureFlow(context, ref));
              }),
            ),
            meta: l10n.firstActionMeasureMeta,
          ),
          option(
            button: Button(
              label: l10n.firstActionExplore,
              kind: ButtonKind.secondary,
              icon: AppIcons.search,
              expand: true,
              platform: resolved,
              onPressed: () => _leave(
                context,
                ref,
                (context) => const ExploreRoute().go(context),
              ),
            ),
            meta: l10n.firstActionExploreMeta,
          ),
        ],
      ),
      actions: Button(
        label: l10n.firstActionSkip,
        kind: ButtonKind.ghost,
        expand: true,
        platform: resolved,
        onPressed: () => unawaited(
          _leave(context, ref, (context) => const HomeRoute().go(context)),
        ),
      ),
    );
  }
}
