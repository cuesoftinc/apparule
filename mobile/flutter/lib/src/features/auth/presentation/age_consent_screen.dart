import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/auth/domain/age_band.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_view_model.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Age and Parent Consent (Figma iOS 68:810, Android 69:853, Light and
/// Dark): the last step of a first sign-in. 18 or older agrees to the terms
/// alone; 13 to 17 needs a parent or guardian's address and the tick that
/// they were asked (the 6 Nov ruling). Nothing is sent yet: the API has no
/// consent endpoint, so the answer goes to the fake repository.
class AgeConsentScreen extends ConsumerStatefulWidget {
  const AgeConsentScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<AgeConsentScreen> createState() => _AgeConsentScreenState();
}

class _AgeConsentScreenState extends ConsumerState<AgeConsentScreen> {
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  final TextEditingController _parentEmail = TextEditingController();
  AgeBand? _band;
  bool _askedParent = false;
  String? _formatError;

  @override
  void dispose() {
    _parentEmail.dispose();
    super.dispose();
  }

  String get _address => _parentEmail.text.trim();

  bool get _canSubmit => switch (_band) {
    null => false,
    AgeBand.adult => true,
    AgeBand.teen => _address.isNotEmpty && _askedParent,
  };

  Future<void> _submit() async {
    final band = _band;
    if (band == null) return;
    if (band == AgeBand.teen &&
        (_address.length > 254 || !_emailShape.hasMatch(_address))) {
      setState(() => _formatError = context.l10n.signInErrorEmailFormat);
      return;
    }
    setState(() => _formatError = null);
    final done = await ref
        .read(ageConsentViewModelProvider.notifier)
        .submit(band, parentEmail: _address);
    if (done && mounted) const FirstActionRoute().go(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final platform = AppPlatform.resolve(context, widget.platform);
    final state = ref.watch(ageConsentViewModelProvider);
    final teen = _band == AgeBand.teen;

    return AuthStepScaffold(
      header: AppHeader(
        style: AppHeaderStyle.largeTitle,
        platform: platform,
        title: l10n.ageTitle,
        eyebrow: l10n.ageEyebrow,
        heading: l10n.ageHeading,
        subtitle: l10n.ageSubtitle,
        backLabel: l10n.signInBack,
        onBack: () => ref.read(ageConsentViewModelProvider.notifier).leave(),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          AppChoiceRow(
            title: l10n.ageAdult,
            detail: l10n.ageAdultDetail,
            selected: _band == AgeBand.adult,
            onChanged: (_) => setState(() {
              _band = AgeBand.adult;
              _formatError = null;
            }),
          ),
          AppChoiceRow(
            title: l10n.ageTeen,
            detail: l10n.ageTeenDetail,
            selected: teen,
            onChanged: (_) => setState(() => _band = AgeBand.teen),
          ),
          if (teen) ...<Widget>[
            AppTextField(
              label: l10n.ageParentEmailLabel,
              controller: _parentEmail,
              hintText: l10n.ageParentEmailHint,
              helperText: l10n.ageParentEmailHelper,
              errorText: _formatError,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              autofillHints: const <String>[AutofillHints.email],
              onChanged: (_) => setState(() => _formatError = null),
              onSubmitted: (_) => _canSubmit ? _submit() : null,
            ),
            AppChoiceRow(
              title: l10n.ageAskedParent,
              selected: _askedParent,
              control: AppChoiceControl.checkbox,
              onChanged: (value) => setState(() => _askedParent = value),
            ),
          ],
          if (state.hasError)
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.signInErrorGeneric,
                style: typography.caption.copyWith(color: colors.stateDanger),
              ),
            ),
        ],
      ),
      actions: Button(
        label: teen ? l10n.ageSendConsent : l10n.ageContinue,
        expand: true,
        platform: platform,
        loading: state.isLoading,
        onPressed: _canSubmit ? _submit : null,
      ),
    );
  }
}
