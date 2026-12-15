import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/public_origin.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/earnings/presentation/designer_minor_state.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_view_model.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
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
/// form and lands on Earnings. The brand name starts empty and Create waits
/// for the Designer terms, as the web form does; the Figma fields with no
/// backend (location, link, cover photo) are not drawn.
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
  bool _agreed = false;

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
        const PayoutAccountRoute().pushReplacement(context);
      } else {
        // An account the API never pays gets no banking form.
        const EarningsRoute().pushReplacement(context);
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
    }

    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppTextField(
          label: l10n.designerOnboardingDisplayName,
          hintText: l10n.fieldHintBrandName,
          controller: _displayName,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        AppTextField(
          label: l10n.designerOnboardingUsername,
          hintText: l10n.fieldHintUsername,
          controller: _username,
          helperText: l10n.designerOnboardingUsernameHelper(
            kPublicHost,
            _username.text,
          ),
          autofillHints: const <String>[AutofillHints.username],
          onChanged: (_) => setState(() {}),
        ),
        AppTextField(
          label: l10n.designerOnboardingBio,
          controller: _bio,
          hintText: l10n.designerOnboardingBioHint,
          helperText: l10n.designerOnboardingBioHelper,
        ),
        AppChoiceRow(
          title: l10n.designerOnboardingTerms,
          selected: _agreed,
          control: AppChoiceControl.checkbox,
          onChanged: (value) => setState(() => _agreed = value),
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

    // Designers are 18 and over: the reason, and no form to fill in.
    if (isUnderEighteen(ref)) {
      return DesignerMinorScreen(
        heading: l10n.designerOnboardingTitle,
        onBack: back,
      );
    }

    final create = Button(
      label: l10n.designerOnboardingCreate,
      loading: _creating,
      expand: true,
      // Disabled until both required identity fields exist and the Designer
      // terms are agreed, so an empty create can never fire.
      onPressed:
          _username.text.trim().isEmpty ||
              _displayName.text.trim().isEmpty ||
              !_agreed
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
        fields: loading ? const _FormSkeleton() : fields,
        actions: <Widget>[create],
      );
    }

    return AppScreen(
      surface: true,
      heading: l10n.designerOnboardingTitle,
      onBack: back,
      backLabel: l10n.screenBackLabel,
      actions: <Widget>[create],
      actionPlacement: AppActionPlacement.footer,
      body: Builder(
        builder: (context) => switch (prefill) {
          AsyncLoading() when !_hydrated => ListView(
            physics: const NeverScrollableScrollPhysics(),
            padding: appScrollPadding(context, EdgeInsets.zero),
            children: <Widget>[
              AppPageLead(subtitle: l10n.designerOnboardingLead),
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s8,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s12,
                ),
                child: _FormSkeleton(),
              ),
              const AppScreenTail(),
            ],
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
              const AppScreenTail(),
            ],
          ),
        },
      ),
    );
  }
}

/// The onboarding form loading: the label and field of the username, the
/// display name and the bio, then the terms row, in the loaded form's order.
class _FormSkeleton extends StatelessWidget {
  const _FormSkeleton();

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          SkeletonField(),
          SkeletonField(labelWidth: 112),
          SkeletonField(labelWidth: 48),
          Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Skeleton.block(width: 24, height: 24, radius: 6),
              Expanded(child: Skeleton.block(width: 200, height: 12)),
            ],
          ),
        ],
      ),
    );
  }
}
