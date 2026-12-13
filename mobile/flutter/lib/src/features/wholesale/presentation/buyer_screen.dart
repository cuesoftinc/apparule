import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/presentation/verification_card.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The buyer account: store details, the staff check and the way into the
/// inquiries.
class BuyerScreen extends ConsumerWidget {
  const BuyerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(myBuyerProvider);
    return LivePage(
      title: l10n.buyerTitle,
      body: switch (profile) {
        AsyncValue(hasValue: true, :final value) => _BuyerBody(profile: value),
        AsyncError() => LiveLoadFailed(
          title: l10n.buyerLoadFailedTitle,
          onRetry: () => ref.invalidate(myBuyerProvider),
        ),
        _ => LiveFormSkeleton(
          fields: <Widget>[
            const SkeletonField(labelWidth: 88),
            SkeletonTextBar(style: context.appType.label, width: 72),
            Skeleton.block(
              width: double.infinity,
              height: 44,
              radius: context.appRadii.full,
            ),
            const SkeletonField(labelWidth: 40),
            const SkeletonField(labelWidth: 64),
            const SkeletonField(labelWidth: 64),
            SkeletonField(
              labelWidth: 56,
              height: LiveFormSkeleton.multilineHeight(context),
            ),
          ],
        ),
      },
    );
  }
}

class _BuyerBody extends ConsumerStatefulWidget {
  const _BuyerBody({required this.profile});

  final BuyerProfile? profile;

  @override
  ConsumerState<_BuyerBody> createState() => _BuyerBodyState();
}

class _BuyerBodyState extends ConsumerState<_BuyerBody> {
  late final TextEditingController _name;
  late final TextEditingController _city;
  late final TextEditingController _country;
  late final TextEditingController _website;
  late final TextEditingController _about;
  late StoreType _type;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p?.storeName ?? '');
    _city = TextEditingController(text: p?.city ?? '');
    _country = TextEditingController(text: p?.country ?? '');
    _website = TextEditingController(text: p?.website ?? '');
    _about = TextEditingController(text: p?.about ?? '');
    _type = p?.storeType ?? StoreType.boutique;
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _name,
      _city,
      _country,
      _website,
      _about,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = context.l10n;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = l10n.buyerStoreNameRequired);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final ok = await runAction(context, () async {
      await ref
          .read(wholesaleRepositoryProvider)
          .saveProfile(
            BuyerProfile(
              storeName: _name.text.trim(),
              storeType: _type,
              city: _city.text.trim(),
              country: _country.text.trim(),
              website: _website.text.trim(),
              about: _about.text.trim(),
            ),
          );
    }, failureText: l10n.buyerSaveFailed);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ref
        ..invalidate(myBuyerProvider)
        ..invalidate(myRolesProvider);
      showAppToast(context, l10n.buyerSavedToast, kind: ToastKind.success);
    }
  }

  Future<void> _request(String url, String note) async {
    final ok = await runAction(context, () async {
      await ref
          .read(wholesaleRepositoryProvider)
          .requestVerification(evidenceUrl: url, note: note);
    }, failureText: context.l10n.verificationRequestFailed);
    if (ok && mounted) {
      ref.invalidate(myBuyerProvider);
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
      () => ref.read(wholesaleRepositoryProvider).leave(),
    );
    if (ok && mounted) {
      ref
        ..invalidate(myBuyerProvider)
        ..invalidate(myRolesProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = widget.profile;
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Text(
                l10n.buyerIntro,
                style: context.appType.body.copyWith(
                  color: context.appColors.textSecondary,
                ),
              ),
              AppTextField(
                label: l10n.buyerStoreName,
                hintText: l10n.fieldHintStoreName,
                controller: _name,
                errorText: _error,
                maxLength: 120,
                enabled: !_saving,
              ),
              Text(l10n.buyerStoreType, style: context.appType.label),
              AppSegmentedControl<StoreType>(
                selected: _type,
                onChanged: _saving ? null : (t) => setState(() => _type = t),
                segments: <(StoreType, String)>[
                  (StoreType.boutique, l10n.buyerTypeBoutique),
                  (StoreType.retailBuyer, l10n.buyerTypeRetail),
                ],
              ),
              AppTextField(
                label: l10n.buyerCity,
                hintText: l10n.padRequestHintCity,
                controller: _city,
                enabled: !_saving,
              ),
              AppTextField(
                label: l10n.buyerCountry,
                hintText: l10n.fieldHintCountryName,
                controller: _country,
                enabled: !_saving,
              ),
              AppTextField(
                label: l10n.buyerWebsite,
                hintText: l10n.fieldHintUrl,
                controller: _website,
                keyboardType: TextInputType.url,
                enabled: !_saving,
              ),
              AppTextField(
                label: l10n.buyerAbout,
                hintText: l10n.fieldHintStoreAbout,
                controller: _about,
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
            key: ValueKey<Object>(profile.verification.status),
            verification: profile.verification,
            onRequest: _request,
          ),
          AppFlatRow(
            icon: AppIcons.messages,
            title: l10n.inquiriesTitle,
            detail: l10n.buyerInquiriesMeta,
            onPressed: () =>
                unawaited(const InquiriesRoute().push<void>(context)),
          ),
          if (ref.capabilityOn(Capability.pressBuyers))
            AppFlatRow(
              icon: AppIcons.receipt,
              title: l10n.wholesaleOrdersTitle,
              detail: l10n.wholesaleOrdersMeta,
              onPressed: () =>
                  unawaited(const WholesaleOrdersRoute().push<void>(context)),
            ),
          AppFlatRow(
            icon: AppIcons.close,
            title: l10n.buyerLeave,
            destructive: true,
            chevron: false,
            onPressed: () => unawaited(_leave()),
          ),
        ],
      ],
    );
  }
}
