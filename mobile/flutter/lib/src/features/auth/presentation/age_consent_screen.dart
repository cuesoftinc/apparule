import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/auth/domain/age_band.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_view_model.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Age and Parent Consent (Figma iOS 68:810, Android 69:853, Light and
/// Dark): the last step of a first sign-in. 18 or older agrees to the terms
/// alone; 13 to 17 needs a parent or guardian's name and address and the
/// tick that they were asked (R31; no date of birth, R104). The engine emails
/// that address a link to approve the account; until a parent approves, the
/// account is held on its Parent Approval screen. Under 13 is refused: the
/// engine stores nothing and the screen shows a plain refusal with Sign Out.
class AgeConsentScreen extends ConsumerStatefulWidget {
  const AgeConsentScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<AgeConsentScreen> createState() => _AgeConsentScreenState();
}

class _AgeConsentScreenState extends ConsumerState<AgeConsentScreen> {
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  static const int _nameMin = 2;
  static const int _nameMax = 80;

  final TextEditingController _parentName = TextEditingController();
  final TextEditingController _parentEmail = TextEditingController();
  AgeBand? _band;
  bool _askedParent = false;
  bool _refused = false;
  String? _formatError;

  @override
  void dispose() {
    _parentName.dispose();
    _parentEmail.dispose();
    super.dispose();
  }

  String get _name => _parentName.text.trim();
  String get _address => _parentEmail.text.trim();

  bool get _nameValid => _name.length >= _nameMin && _name.length <= _nameMax;

  bool get _canSubmit => switch (_band) {
    null => false,
    AgeBand.adult || AgeBand.under13 => true,
    AgeBand.teen => _nameValid && _address.isNotEmpty && _askedParent,
  };

  Future<void> _submit() async {
    final band = _band;
    if (band == null) return;
    if (band == AgeBand.under13) {
      await ref.read(ageConsentViewModelProvider.notifier).declareUnder13();
      if (mounted) setState(() => _refused = true);
      return;
    }
    if (band == AgeBand.teen &&
        (_address.length > 254 || !_emailShape.hasMatch(_address))) {
      setState(() => _formatError = context.l10n.signInErrorEmailFormat);
      return;
    }
    setState(() => _formatError = null);
    final done = await ref
        .read(ageConsentViewModelProvider.notifier)
        .submit(band, parentEmail: _address, parentName: _name);
    if (!done || !mounted) return;
    // The body question follows the age step; it leaves for the feed (R3).
    // A 13 to 17 account is held on Parent Approval and answers it in Settings.
    if (band == AgeBand.adult) {
      const BodyChoiceRoute().go(context);
    } else {
      const HomeRoute().go(context);
    }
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
    if (_refused) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: AppIcons.lock,
              title: l10n.ageUnder13Heading,
              body: l10n.ageUnder13Body,
              actionLabel: l10n.ageUnder13SignOut,
              onAction: () =>
                  ref.read(ageConsentViewModelProvider.notifier).leave(),
            ),
          ),
        ),
      );
    }
    final nameShort = _name.isNotEmpty && _name.length < _nameMin;
    final ownAddress =
        state.hasError && apiErrorCode(state.error!) == 'parent_email_own';

    return AuthStepScaffold(
      header: AppHeader(
        platform: platform,
        title: l10n.ageHeading,
        backLabel: l10n.signInBack,
        onBack: () => ref.read(ageConsentViewModelProvider.notifier).leave(),
      ),
      lead: AppPageLead(eyebrow: l10n.ageEyebrow, subtitle: l10n.ageSubtitle),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s8,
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
          AppChoiceRow(
            title: l10n.ageUnder13,
            detail: l10n.ageUnder13Detail,
            selected: _band == AgeBand.under13,
            onChanged: (_) => setState(() {
              _band = AgeBand.under13;
              _formatError = null;
            }),
          ),
          if (teen) ...<Widget>[
            AppTextField(
              label: l10n.ageParentNameLabel,
              controller: _parentName,
              hintText: l10n.ageParentNameHint,
              errorText: nameShort ? l10n.ageParentNameShort : null,
              keyboardType: TextInputType.name,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.words,
              inputFormatters: <TextInputFormatter>[
                LengthLimitingTextInputFormatter(_nameMax),
              ],
              onChanged: (_) => setState(() {}),
            ),
            AppTextField(
              label: l10n.ageParentEmailLabel,
              controller: _parentEmail,
              hintText: l10n.ageParentEmailHint,
              helperText: l10n.ageParentEmailHelper,
              errorText:
                  _formatError ?? (ownAddress ? l10n.ageParentEmailOwn : null),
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
          if (state.hasError && !ownAddress)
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
