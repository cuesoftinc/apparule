import 'dart:async';

import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/connect_payouts_screen.dart';
import 'package:apparule/src/features/earnings/presentation/designer_minor_state.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Payout account: a bank select (a sheet of choice rows) and an account
/// number with the Paystack resolution states, then Save pinned in the
/// Actions block. Resolving shows a spinner and "Checking with your bank…",
/// resolved confirms the account name against the profile, failed offers
/// Retry and the contact-support link, and unavailable (an account the
/// API never pays) shows only that sentence: no intro, inputs, footer,
/// retry or save. Paystack handles verification; Apparule never stores a
/// BVN (footer). The country is the profile's own: with none named the
/// screen asks for it, and where a payout account cannot be completed
/// today it says so instead of offering the form.
class PayoutAccountScreen extends ConsumerStatefulWidget {
  const PayoutAccountScreen({super.key});

  @override
  ConsumerState<PayoutAccountScreen> createState() =>
      _PayoutAccountScreenState();
}

class _PayoutAccountScreenState extends ConsumerState<PayoutAccountScreen> {
  final TextEditingController _accountNumber = TextEditingController();

  @override
  void dispose() {
    _accountNumber.dispose();
    super.dispose();
  }

  Future<void> _pickBank(PayoutFormState state) async {
    final picked = await showAppSelectSheet<BankOption>(
      context,
      title: context.l10n.payoutBankLabel,
      selected: state.bank,
      options: <AppSelectOption<BankOption>>[
        for (final bank in state.banks)
          AppSelectOption<BankOption>(value: bank, label: bank.name),
      ],
    );
    if (picked != null) {
      ref.read(payoutAccountViewModelProvider.notifier).setBank(picked);
    }
  }

  Future<void> _save() async {
    final saved = await ref
        .read(payoutAccountViewModelProvider.notifier)
        .save();
    if (saved && mounted) {
      showAppToast(
        context,
        context.l10n.payoutSavedToast,
        kind: ToastKind.success,
      );
      if (context.canPop()) {
        context.pop();
      } else {
        const EarningsRoute().go(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final state = ref.watch(payoutAccountViewModelProvider);
    final unavailable = state.phase == PayoutFormPhase.unavailable;
    final where = ref.watch(payoutBanksProvider);
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        const SettingsRoute().go(context);
      }
    }

    // Payouts are for designers aged 18 and over: no bank form and no Stripe
    // onboarding for an account under 18.
    if (isUnderEighteen(ref)) {
      return DesignerMinorScreen(heading: l10n.payoutTitle, onBack: back);
    }
    // Paid through Stripe Connect: no bank form, Stripe's own onboarding.
    if (where.value?.route == PayoutRoute.stripe) {
      return const ConnectPayoutsScreen();
    }

    // No form where it cannot be completed: no country, a country payouts
    // do not reach yet, or a list that could not be read.
    final Widget? blocked = switch (where) {
      AsyncData(:final value) when !value.available && value.country == null =>
        StateMessage(
          kind: StateMessageKind.empty,
          icon: AppIcons.mapPin,
          title: l10n.payoutNoCountryTitle,
          body: l10n.payoutNoCountryBody,
          actionLabel: l10n.payoutNoCountryCta,
          onAction: () =>
              unawaited(const EditProfileRoute().push<void>(context)),
        ),
      AsyncData(:final value) when !value.available => StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.wallet,
        title: l10n.payoutUnavailableTitle(
          countryByCode(
                ref.watch(countriesProvider).value,
                value.country,
              )?.name ??
              value.country!,
        ),
        body: l10n.payoutUnavailableBody,
      ),
      AsyncError() when !where.hasValue => StateMessage(
        kind: StateMessageKind.error,
        icon: AppIcons.alert,
        title: l10n.payoutBanksErrorTitle,
        body: l10n.payoutBanksErrorBody,
        actionLabel: l10n.payoutBanksErrorCta,
        onAction: () => ref.invalidate(payoutBanksProvider),
      ),
      _ => null,
    };
    if (blocked != null && !unavailable) {
      return AppScreen(
        heading: l10n.payoutTitle,
        onBack: back,
        backLabel: l10n.screenBackLabel,
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            child: blocked,
          ),
        ),
      );
    }

    final status = switch (state.phase) {
      PayoutFormPhase.idle => const SizedBox.shrink(),
      PayoutFormPhase.resolving => AppSurface(
        child: Semantics(
          liveRegion: true,
          label: l10n.payoutResolving,
          child: const ExcludeSemantics(
            child: Row(
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Skeleton.block(width: 36, height: 36, round: true),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Skeleton.block(width: 160, height: 12),
                    Skeleton.block(width: 220, height: 12),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      PayoutFormPhase.resolved => AppSurface(
        child: AppInfoRow(
          icon: AppIcons.check,
          title: state.resolution?.accountName ?? '',
          detail: l10n.payoutResolvedHelper,
        ),
      ),
      PayoutFormPhase.unavailable => AppSurface(
        child: Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Icon(
                AppIcons.alert,
                size: AppIconTokens.sm,
                color: colors.textSecondary,
              ),
              Expanded(
                child: Text(
                  l10n.payoutUnavailable,
                  style: typography.bodyStrong.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      PayoutFormPhase.failed => AppSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                Icon(
                  AppIcons.alert,
                  size: AppIconTokens.sm,
                  color: colors.stateDanger,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s2,
                    children: <Widget>[
                      Text(
                        l10n.payoutFailedTitle,
                        style: typography.bodyStrong.copyWith(
                          color: colors.stateDanger,
                        ),
                      ),
                      Text(
                        l10n.payoutFailedHelper,
                        style: typography.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Button(
              label: l10n.payoutRetry,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () =>
                  ref.read(payoutAccountViewModelProvider.notifier).retry(),
            ),
            Center(
              child: Button(
                label: l10n.payoutContactSupport,
                kind: ButtonKind.ghost,
                size: ButtonSize.sm,
                onPressed: () => launchUrl(
                  Uri.parse(kSupportUrl),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
          ],
        ),
      ),
    };

    final fields = <Widget>[
      AppSelectField(
        label: l10n.payoutBankLabel,
        value: state.bank?.name,
        hintText: l10n.payoutBankHint,
        onPressed: state.banks.isEmpty ? null : () => _pickBank(state),
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      AppTextField(
        label: l10n.payoutAccountNumberLabel,
        controller: _accountNumber,
        hintText: l10n.payoutAccountNumberHint,
        keyboardType: TextInputType.number,
        inputFormatters: <TextInputFormatter>[
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        onChanged: (value) => ref
            .read(payoutAccountViewModelProvider.notifier)
            .setAccountNumber(value),
      ),
      const SizedBox(height: AppSpaceTokens.s20),
      status,
      const SizedBox(height: AppSpaceTokens.s32),
      Text(
        l10n.payoutFooter,
        textAlign: TextAlign.center,
        style: typography.caption.copyWith(color: colors.textSecondary),
      ),
    ];
    final save = Button(
      label: l10n.payoutSave,
      loading: state.saving,
      expand: true,
      onPressed: state.phase == PayoutFormPhase.resolved ? _save : null,
    );
    // An iPad window: the form beside the designer photo (C84).
    if (isYouFormWide(context)) {
      return YouFormPage(
        media: const YouCoverImage(
          image: AssetImage(youDesignerPhoto),
          alignment: youDesignerPhotoAlignment,
        ),
        title: l10n.payoutTitle,
        backLabel: l10n.screenBackLabel,
        onBack: back,
        lead: unavailable
            ? const SizedBox.shrink()
            : AppPageLead(subtitle: l10n.payoutIntro),
        fields: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: unavailable ? <Widget>[status] : fields,
        ),
        actions: <Widget>[if (!unavailable) save],
      );
    }

    return AppScreen(
      heading: l10n.payoutTitle,
      subtitle: unavailable ? null : l10n.payoutIntro,
      onBack: back,
      backLabel: l10n.screenBackLabel,
      actions: <Widget>[if (!unavailable) save],
      body: Builder(
        builder: (context) => ListView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s12,
              AppSpaceTokens.s20,
              AppSpaceTokens.s24,
            ),
          ),
          children: unavailable ? <Widget>[status] : fields,
        ),
      ),
    );
  }
}
