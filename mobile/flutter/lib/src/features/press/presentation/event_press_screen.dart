import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:apparule/src/features/press/presentation/press_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The host's press page for an event: the requests for a pass, each with the
/// outlet and badge, approved or declined here, and the event's press kit.
class EventPressScreen extends ConsumerWidget {
  const EventPressScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final requests = ref.watch(eventAccreditationsProvider(eventId));

    Future<void> decide(Accreditation request, {required bool approve}) async {
      final ok = await runAction(context, () async {
        await ref
            .read(pressRepositoryProvider)
            .decideAccreditation(request.id, approve: approve);
      });
      if (ok) ref.invalidate(eventAccreditationsProvider(eventId));
    }

    final children = <Widget>[
      AppFlatRow(
        icon: AppIcons.image,
        title: l10n.pressKitTitle,
        onPressed: () =>
            unawaited(EventPressKitRoute(id: eventId).push<void>(context)),
      ),
      AppSectionHead(l10n.pressAccreditationsTitle),
      switch (requests) {
        AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Text(
              l10n.pressAccreditationsEmpty,
              style: context.appType.body.copyWith(
                color: context.appColors.textSecondary,
              ),
            ),
          ),
        AsyncValue(:final value?) => Column(
          children: <Widget>[
            for (final request in value.items)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Text(
                      '${request.pressName} · ${request.outlet}',
                      style: context.appType.bodyStrong,
                    ),
                    Text(
                      request.pressBadge
                          ? l10n.verificationVerified
                          : l10n.verificationUnverified,
                      style: context.appType.caption,
                    ),
                    if (request.note.isNotEmpty) Text(request.note),
                    if (request.state == AccreditationState.requested)
                      Row(
                        spacing: AppSpaceTokens.s8,
                        children: <Widget>[
                          Button(
                            label: l10n.pressApprove,
                            size: ButtonSize.sm,
                            onPressed: () =>
                                unawaited(decide(request, approve: true)),
                          ),
                          Button(
                            label: l10n.pressDecline,
                            kind: ButtonKind.secondary,
                            size: ButtonSize.sm,
                            onPressed: () =>
                                unawaited(decide(request, approve: false)),
                          ),
                        ],
                      )
                    else
                      Text(
                        accreditationLabel(context, request.state),
                        style: context.appType.caption,
                      ),
                  ],
                ),
              ),
          ],
        ),
        AsyncError() => LiveLoadFailed(
          title: l10n.pressLoadFailedTitle,
          onRetry: () => ref.invalidate(eventAccreditationsProvider(eventId)),
        ),
        _ => const Column(
          children: <Widget>[
            _RequestSkeleton(),
            _RequestSkeleton(),
            _RequestSkeleton(),
          ],
        ),
      },
    ];
    final loaded = requests.value;
    return LivePage(
      title: l10n.pressAccreditationsTitle,
      body: loaded == null
          ? ListView(children: children)
          : PagedChildrenView<Accreditation>(
              state: loaded,
              notifier: ref.read(eventAccreditationsProvider(eventId).notifier),
              skeleton: const _RequestSkeleton(),
              padding: EdgeInsets.zero,
              screenInsets: false,
              systemPadding: true,
              children: children,
            ),
    );
  }
}

/// Opens the request sheet of a journalist asking for a pass to [eventId].
Future<void> requestPressPass(
  BuildContext context,
  WidgetRef ref,
  String eventId, {
  String? title,
  VoidCallback? onSent,
}) async {
  final note = await Sheet.show<String>(
    context,
    title: title ?? context.l10n.pressRequestPass,
    child: const _PassForm(),
  );
  if (note == null || !context.mounted) return;
  final ok = await runAction(context, () async {
    await ref
        .read(pressRepositoryProvider)
        .requestAccreditation(eventId, note: note);
  }, failureText: context.l10n.pressRequestFailed);
  if (ok && context.mounted) {
    onSent?.call();
    ref.invalidate(myAccreditationsProvider);
    showAppToast(
      context,
      context.l10n.pressRequestSent,
      kind: ToastKind.success,
    );
  }
}

class _PassForm extends StatefulWidget {
  const _PassForm();

  @override
  State<_PassForm> createState() => _PassFormState();
}

class _PassFormState extends State<_PassForm> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppTextField(
          label: l10n.pressRequestNote,
          hintText: l10n.fieldHintNoteOrganiser,
          controller: _note,
          minLines: 3,
          maxLines: 5,
          maxLength: 500,
        ),
        Button(
          label: l10n.pressRequestSend,
          expand: true,
          onPressed: () => Navigator.of(context).pop(_note.text.trim()),
        ),
      ],
    );
  }
}

/// One pass request while it loads: the name and outlet line, the check line,
/// the note and the Approve and Decline buttons, in the request's padding.
class _RequestSkeleton extends StatelessWidget {
  const _RequestSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          SkeletonTextBar(style: type.bodyStrong, width: 220),
          SkeletonTextBar(style: type.caption, width: 80),
          SkeletonTextBar(style: type.body, width: 180),
          const Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              SkeletonButton(size: ButtonSize.sm, width: 96),
              SkeletonButton(size: ButtonSize.sm, width: 96),
            ],
          ),
        ],
      ),
    );
  }
}
