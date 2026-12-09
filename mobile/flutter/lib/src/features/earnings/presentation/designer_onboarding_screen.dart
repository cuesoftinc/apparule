import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_view_model.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Become a Designer (Figma 562:21520): the lead line over the form (brand
/// name, username with the page URL helper, bio) on the Surface fill, with
/// Create pinned in the Actions block. Creating hands off to the payout form
/// ("Post right away — add banking details when you're ready to accept
/// requests"); an account the API never pays gets neither that line nor the
/// form and lands on Earnings. The Figma fields with no backend (location,
/// link, cover photo, terms) are not drawn.
class DesignerOnboardingScreen extends ConsumerStatefulWidget {
  const DesignerOnboardingScreen({super.key});

  @override
  ConsumerState<DesignerOnboardingScreen> createState() =>
      _DesignerOnboardingScreenState();
}

class _DesignerOnboardingScreenState
    extends ConsumerState<DesignerOnboardingScreen> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _displayName = TextEditingController();
  final TextEditingController _bio = TextEditingController();
  bool _hydrated = false;
  bool _creating = false;

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    _bio.dispose();
    super.dispose();
  }

  /// D20 (CLASS 4): the create call runs through `runAction` — a
  /// repository failure rolls into the shared toast instead of a silent
  /// loading-flash reset; the typed form survives untouched. Empty
  /// username/display name never reach the repository at all (the CTA is
  /// disabled by construction — web "Display name is required" parity).
  Future<void> _create() async {
    setState(() => _creating = true);
    try {
      final created = await runAction(
        context,
        () => ref
            .read(designerOnboardingViewModelProvider.notifier)
            .create(
              username: _username.text,
              displayName: _displayName.text,
              bio: _bio.text,
            ),
      );
      if (!created || !mounted) return;
      final status = await ref.read(designerStatusProvider.future);
      if (!mounted) return;
      if (status.payoutsAvailable) {
        // B8: intro → banking form. replace() keeps back = the gear.
        openSettingsPage(
          context,
          ref,
          SettingsPage.payoutAccount,
          const PayoutAccountRoute(),
          replace: true,
        );
      } else {
        // An account the API never pays gets no banking form.
        openSettingsPage(
          context,
          ref,
          SettingsPage.earnings,
          const EarningsRoute(),
          replace: true,
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final prefill = ref.watch(designerOnboardingViewModelProvider);
    final payoutsAvailable =
        ref.watch(designerStatusProvider).value?.payoutsAvailable ?? true;

    if (prefill case AsyncData(:final value) when !_hydrated) {
      _hydrated = true;
      _username.text = value.username;
      _displayName.text = value.displayName;
    }

    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppTextField(
          label: l10n.designerOnboardingDisplayName,
          controller: _displayName,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        AppTextField(
          label: l10n.designerOnboardingUsername,
          controller: _username,
          helperText: l10n.designerOnboardingUsernameHelper(_username.text),
          autofillHints: const <String>[AutofillHints.username],
          onChanged: (_) => setState(() {}),
        ),
        AppTextField(
          label: l10n.designerOnboardingBio,
          controller: _bio,
          hintText: l10n.designerOnboardingBioHint,
          helperText: l10n.designerOnboardingBioHelper,
        ),
        if (payoutsAvailable)
          Text(
            l10n.designerOnboardingFooter,
            style: typography.caption.copyWith(color: colors.textSecondary),
          ),
      ],
    );
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        const SettingsRoute().go(context);
      }
    }

    final create = Button(
      label: l10n.designerOnboardingCreate,
      loading: _creating,
      expand: true,
      // Disabled until both required identity fields exist, so an empty
      // create can never fire (and so never silently no-op).
      onPressed:
          _username.text.trim().isEmpty || _displayName.text.trim().isEmpty
          ? null
          : _create,
    );
    final loading = prefill is AsyncLoading && !_hydrated;
    // An iPad window: the form beside the designer photo (C84).
    if (isYouFormWide(context)) {
      return YouFormPage(
        media: const YouCoverImage(
          image: AssetImage(youDesignerPhoto),
          alignment: youDesignerPhotoAlignment,
        ),
        title: l10n.designerOnboardingTitle,
        backLabel: l10n.screenBackLabel,
        onBack: back,
        lead: AppPageLead(subtitle: l10n.designerOnboardingLead),
        fields: loading ? const AppFlatSkeleton() : fields,
        actions: <Widget>[create],
      );
    }

    return AppHeaderPage(
      surface: true,
      heading: l10n.designerOnboardingTitle,
      onBack: back,
      backLabel: l10n.screenBackLabel,
      actions: <Widget>[create],
      body: switch (prefill) {
        AsyncLoading() when !_hydrated => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[AppFlatSkeleton()],
          ),
        ),
        _ => ListView(
          padding: appScrollPadding(context, EdgeInsets.zero),
          children: <Widget>[
            AppPageLead(subtitle: l10n.designerOnboardingLead),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                AppSpaceTokens.s8,
                AppSpaceTokens.s16,
                AppSpaceTokens.s12,
              ),
              child: fields,
            ),
          ],
        ),
      },
    );
  }
}
