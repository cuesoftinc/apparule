import 'dart:async';

import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:apparule/src/features/press/presentation/verification_card.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The press account: outlet details, the staff check and its badge, the
/// passes asked for and the early access replays.
class PressScreen extends ConsumerWidget {
  const PressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(myPressProvider);
    return LivePage(
      title: l10n.pressTitle,
      body: switch (profile) {
        AsyncValue(hasValue: true, :final value) => _PressBody(profile: value),
        AsyncError() => LiveLoadFailed(
          title: l10n.pressLoadFailedTitle,
          onRetry: () => ref.invalidate(myPressProvider),
        ),
        _ => LiveFormSkeleton(
          fields: <Widget>[
            const SkeletonLabeledField(labelWidth: 64),
            const SkeletonLabeledField(labelWidth: 96),
            const SkeletonLabeledField(labelWidth: 72),
            const SkeletonLabeledField(labelWidth: 64),
            SkeletonLabeledField(
              labelWidth: 40,
              height: LiveFormSkeleton.multilineHeight(context),
            ),
          ],
        ),
      },
    );
  }
}

class _PressBody extends ConsumerStatefulWidget {
  const _PressBody({required this.profile});

  final PressProfile? profile;

  @override
  ConsumerState<_PressBody> createState() => _PressBodyState();
}

class _PressBodyState extends ConsumerState<_PressBody> {
  late final TextEditingController _outlet;
  late final TextEditingController _url;
  late final TextEditingController _role;
  late final TextEditingController _country;
  late final TextEditingController _bio;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _outlet = TextEditingController(text: p?.outlet ?? '');
    _url = TextEditingController(text: p?.outletUrl ?? '');
    _role = TextEditingController(text: p?.jobTitle ?? '');
    _country = TextEditingController(text: p?.country ?? '');
    _bio = TextEditingController(text: p?.bio ?? '');
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _outlet,
      _url,
      _role,
      _country,
      _bio,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = context.l10n;
    if (_outlet.text.trim().isEmpty) {
      setState(() => _error = l10n.pressOutletRequired);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final ok = await runAction(context, () async {
      await ref
          .read(pressRepositoryProvider)
          .saveProfile(
            PressProfile(
              outlet: _outlet.text.trim(),
              outletUrl: _url.text.trim(),
              jobTitle: _role.text.trim(),
              country: _country.text.trim(),
              bio: _bio.text.trim(),
            ),
          );
    }, failureText: l10n.pressSaveFailed);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ref
        ..invalidate(myPressProvider)
        ..invalidate(myRolesProvider);
      showAppToast(context, l10n.pressSavedToast, kind: ToastKind.success);
    }
  }

  Future<void> _request(String url, String note) async {
    final ok = await runAction(context, () async {
      await ref
          .read(pressRepositoryProvider)
          .requestVerification(evidenceUrl: url, note: note);
    }, failureText: context.l10n.verificationRequestFailed);
    if (ok && mounted) {
      ref.invalidate(myPressProvider);
      showAppToast(
        context,
        context.l10n.verificationSentToast,
        kind: ToastKind.success,
      );
    }
  }

  Future<void> _leave() async {
    final ok = await runAction(
      context,
      () => ref.read(pressRepositoryProvider).leave(),
    );
    if (ok && mounted) {
      ref
        ..invalidate(myPressProvider)
        ..invalidate(myRolesProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = widget.profile;
    final passes = ref.watch(myAccreditationsProvider);
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Text(
              l10n.pressIntro,
              style: context.appType.body.copyWith(
                color: context.appColors.textSecondary,
              ),
            ),
            AppTextField(
              label: l10n.pressOutlet,
              hintText: l10n.fieldHintOutlet,
              controller: _outlet,
              errorText: _error,
              maxLength: 120,
              enabled: !_saving,
            ),
            AppTextField(
              label: l10n.pressOutletUrl,
              hintText: l10n.fieldHintUrl,
              controller: _url,
              keyboardType: TextInputType.url,
              enabled: !_saving,
            ),
            AppTextField(
              label: l10n.pressJobTitle,
              hintText: l10n.fieldHintRole,
              controller: _role,
              maxLength: 80,
              enabled: !_saving,
            ),
            AppTextField(
              label: l10n.pressCountry,
              hintText: l10n.fieldHintCountryName,
              controller: _country,
              enabled: !_saving,
            ),
            AppTextField(
              label: l10n.pressBio,
              hintText: l10n.fieldHintPressBio,
              controller: _bio,
              minLines: 3,
              maxLines: 6,
              maxLength: 600,
              enabled: !_saving,
            ),
            Button(
              label: l10n.pressSave,
              expand: true,
              loading: _saving,
              onPressed: _saving ? null : () => unawaited(_save()),
            ),
          ],
        ),
      ),
      if (profile != null) ...<Widget>[
        VerificationCard(
          key: ValueKey<VerificationStatus>(profile.verification.status),
          verification: profile.verification,
          onRequest: _request,
        ),
        AppSectionHead(l10n.pressPassesSection),
        switch (passes) {
          AsyncValue(:final value?) when value.items.isNotEmpty => Column(
            children: <Widget>[
              for (final pass in value.items)
                AppFlatRow(
                  icon: AppIcons.calendar,
                  title: pass.eventTitle,
                  detail: pass.passCode == null
                      ? accreditationLabel(context, pass.state)
                      : l10n.pressPassCode(pass.passCode!),
                  value: accreditationLabel(context, pass.state),
                  chevron: false,
                ),
            ],
          ),
          _ => Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s16,
            ),
            child: Text(
              l10n.pressPassesEmpty,
              style: context.appType.body.copyWith(
                color: context.appColors.textSecondary,
              ),
            ),
          ),
        },
        AppFlatRow(
          icon: AppIcons.play,
          title: l10n.pressEarlyAccess,
          detail: l10n.pressEarlyAccessMeta,
          onPressed: () =>
              unawaited(const PressReplaysRoute().push<void>(context)),
        ),
        AppFlatRow(
          icon: AppIcons.close,
          title: l10n.pressLeave,
          destructive: true,
          chevron: false,
          onPressed: () => unawaited(_leave()),
        ),
      ],
    ];
    final loaded = profile == null ? null : passes.value;
    if (loaded == null) {
      return ListView(
        padding: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
        children: children,
      );
    }
    return PagedChildrenView<Accreditation>(skeleton: const SizedBox(),
      state: loaded,
      notifier: ref.read(myAccreditationsProvider.notifier),
      skeleton: const SkeletonFlatRow(),
      screenInsets: false,
      children: children,
    );
  }
}

String accreditationLabel(BuildContext context, AccreditationState state) {
  final l10n = context.l10n;
  return switch (state) {
    AccreditationState.requested => l10n.accreditationRequested,
    AccreditationState.approved => l10n.accreditationApproved,
    AccreditationState.declined => l10n.accreditationDeclined,
    AccreditationState.withdrawn => l10n.accreditationWithdrawn,
  };
}

/// Whether [error] is the API refusing a business role for a minor.
bool isAgeRefusal(Object error) =>
    error is NoAccessError && error.reason == 'age_band';
