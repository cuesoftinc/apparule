import 'dart:async';

import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/role_badge.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// A journalist's public press profile: who they are, their outlet, role and
/// country, and the Verified Press badge once staff have checked the outlet.
class PressProfileScreen extends ConsumerWidget {
  const PressProfileScreen({required this.username, super.key});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(pressPublicProfileProvider(username));
    return CapabilityGate(
      capability: Capability.pressBuyers,
      child: LivePage(
        title: l10n.pressProfileTitle,
        body: switch (profile) {
          AsyncValue(:final value?) => _Body(profile: value),
          AsyncError(:final error) when isNotFound(error) =>
            LiveStateView.empty(
              icon: AppIcons.megaphone,
              title: l10n.pressProfileMissing,
            ),
          AsyncError() => LiveLoadFailed(
            title: l10n.pressLoadFailedTitle,
            onRetry: () => ref.invalidate(pressPublicProfileProvider(username)),
          ),
          _ => const _ProfileSkeleton(),
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.profile});

  final PressProfile profile;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final person = profile.person;
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        if (person != null)
          PersonRow(
            name: person.displayName,
            meta: '@${person.username}',
            image: seedMediaImageOrNull(
              person.avatarUrl,
              width: ImageWidth.avatar,
            ),
            avatarSize: AvatarSize.s64,
            nameStyle: context.appType.heading,
            horizontalInset: 0,
          ),
        const SizedBox(height: AppSpaceTokens.s12),
        RoleVerifiedPills(
          pressVerified:
              profile.verification.badge || (person?.pressVerified ?? false),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppFlatRow(
          icon: AppIcons.megaphone,
          title: profile.outlet,
          detail: profile.jobTitle.isEmpty ? null : profile.jobTitle,
          chevron: false,
        ),
        if (profile.country.isNotEmpty)
          AppFlatRow(
            icon: AppIcons.globe,
            title: profile.country,
            chevron: false,
          ),
        if (profile.outletUrl.isNotEmpty)
          AppFlatRow(
            icon: AppIcons.link,
            title: l10n.pressProfileOutletLink,
            detail: profile.outletUrl,
            onPressed: () => unawaited(
              launchUrl(
                Uri.parse(profile.outletUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
        if (profile.bio.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s12),
          UserText(profile.bio, style: context.appType.body),
        ],
      ],
    );
  }
}

/// The public press profile while it loads, in the loaded page's layout: the
/// 64 px avatar beside the name and handle, the role pills, the outlet and
/// country rows and the bio.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              const Skeleton.block(width: 64, height: 64, round: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s4,
                  children: <Widget>[
                    SkeletonText(style: type.heading, width: 160),
                    SkeletonText(style: type.body, width: 100),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          const Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Skeleton.block(width: 96, height: 28, radius: 14),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          const AppFlatRowSkeleton(end: AppFlatSkeletonEnd.none),
          const AppFlatRowSkeleton(detail: false, end: AppFlatSkeletonEnd.none),
          const AppFlatRowSkeleton(),
          const SizedBox(height: AppSpaceTokens.s12),
          SkeletonText(style: type.body, lines: 3),
        ],
      ),
    );
  }
}
