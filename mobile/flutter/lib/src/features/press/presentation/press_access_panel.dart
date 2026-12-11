import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/event_press_screen.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// What a journalist sees under a ticketed show's ticket wall: Request Press
/// Access, the request waiting, the pass once approved with a way back in,
/// the host's note on a decline, or a line that staff must verify the press
/// account first. It draws nothing for an account without the press role.
class PressAccessPanel extends ConsumerWidget {
  const PressAccessPanel({
    required this.streamId,
    required this.onJoin,
    super.key,
  });

  final String streamId;

  /// Reads the show again, now that the pass is approved.
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPress =
        ref.watch(myRolesProvider).value?.contains(pressRole) ?? false;
    if (!isPress || !ref.capabilityOn(Capability.pressBuyers)) {
      return const SizedBox.shrink();
    }
    final access = ref.watch(pressAccessProvider(streamId)).value;
    if (access == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final muted = context.appType.body.copyWith(
      color: context.appColors.textSecondary,
    );

    Future<void> withdraw(String id) async {
      final ok = await runAction(
        context,
        () => ref.read(pressRepositoryProvider).withdrawAccreditation(id),
        failureText: l10n.pressRequestFailed,
      );
      if (ok) ref.invalidate(pressAccessProvider(streamId));
    }

    final Widget body;
    if (!access.verified) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Text(l10n.pressAccessNeedsVerify, style: muted),
          Button(
            label: l10n.pressAccessOpenSettings,
            kind: ButtonKind.secondary,
            onPressed: () => unawaited(const PressRoute().push<void>(context)),
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          if (access.state == PressAccessState.requested) ...<Widget>[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppBadge(
                label: l10n.pressAccessRequested,
                kind: AppBadgeKind.inReview,
              ),
            ),
            if (access.accreditationId case final id?)
              Button(
                label: l10n.pressAccessWithdraw,
                kind: ButtonKind.secondary,
                onPressed: () => unawaited(withdraw(id)),
              ),
          ],
          if (access.state == PressAccessState.approved) ...<Widget>[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppBadge(
                label: l10n.pressAccessApproved,
                kind: AppBadgeKind.fitsYou,
              ),
            ),
            if (access.passCode case final code?)
              Text(l10n.pressPassCode(code), style: muted),
            Button(label: l10n.pressAccessJoin, onPressed: onJoin),
          ],
          if (access.state == PressAccessState.declined)
            access.decisionNote.isEmpty
                ? Text(l10n.pressAccessDeclined, style: muted)
                : UserText(
                    l10n.pressAccessDeclinedNote(access.decisionNote),
                    style: muted,
                  ),
          if (access.canRequest)
            Button(
              label: l10n.pressAccessRequest,
              onPressed: () => unawaited(
                requestPressPass(
                  context,
                  ref,
                  access.eventId,
                  title: l10n.pressAccessRequest,
                  onSent: () => ref.invalidate(pressAccessProvider(streamId)),
                ),
              ),
            ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      child: body,
    );
  }
}
