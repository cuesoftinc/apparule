import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/auth_error_copy.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/features/auth/presentation/email_sign_in_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Email Code · Request (Figma iOS 68:645, Android 69:691, Light and Dark):
/// step 1 of 2, the address, pushed from the Welcome screen. The API answers
/// the same for any address, so the next step never says whether an account
/// exists, and there is never a password (X-1).
class EmailRequestScreen extends ConsumerStatefulWidget {
  const EmailRequestScreen({this.platform, this.phone = false, super.key});

  /// Ask for a number and text the code, not email it.
  final bool phone;

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<EmailRequestScreen> createState() => _EmailRequestScreenState();
}

class _EmailRequestScreenState extends ConsumerState<EmailRequestScreen> {
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp _phoneShape = RegExp(r'^\+[1-9][\d\s().-]{7,20}$');

  final TextEditingController _email = TextEditingController();
  String? _formatError;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  String get _address => _email.text.trim();

  Future<void> _send() async {
    final l10n = context.l10n;
    final phone = widget.phone;
    final shaped = phone
        ? _phoneShape.hasMatch(_address)
        : _address.length <= 254 && _emailShape.hasMatch(_address);
    if (!shaped) {
      setState(
        () => _formatError = phone
            ? l10n.signInErrorPhoneFormat
            : l10n.signInErrorEmailFormat,
      );
      return;
    }
    setState(() => _formatError = null);
    final sent = await ref
        .read(emailSignInViewModelProvider.notifier)
        .requestCode(_address, phone: widget.phone);
    if (sent && mounted) await const EmailCodeRoute().push<void>(context);
  }

  void _onChanged(String _) {
    ref.read(emailSignInViewModelProvider.notifier).clearError();
    if (_formatError != null) setState(() => _formatError = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final platform = AppPlatform.resolve(context, widget.platform);
    final state = ref.watch(emailSignInViewModelProvider);
    final apiError = state.hasError ? state.error : null;
    final invalidAddress =
        apiError is AuthException &&
        apiError.code == AuthErrorCode.invalidEmail;
    final fieldError =
        _formatError ??
        (invalidAddress
            ? (widget.phone
                  ? l10n.signInErrorPhoneFormat
                  : l10n.signInErrorEmailFormat)
            : null);
    final notice = apiError != null && !invalidAddress
        ? authErrorCopy(l10n, apiError)
        : null;

    return AuthStepScaffold(
      header: AppHeader(
        platform: platform,
        title: widget.phone
            ? l10n.phoneRequestHeading
            : l10n.emailRequestHeading,
        backLabel: l10n.signInBack,
        onBack: () => context.pop(),
      ),
      lead: AppPageLead(
        eyebrow: l10n.emailRequestEyebrow,
        subtitle: widget.phone
            ? l10n.phoneRequestSubtitle
            : l10n.emailRequestSubtitle,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppTextField(
            label: widget.phone
                ? l10n.phoneRequestLabel
                : l10n.emailRequestLabel,
            controller: _email,
            hintText: widget.phone
                ? l10n.phoneRequestHint
                : l10n.emailRequestHint,
            helperText: widget.phone
                ? l10n.phoneRequestHelper
                : l10n.emailRequestHelper,
            errorText: fieldError,
            autofocus: true,
            keyboardType: widget.phone
                ? TextInputType.phone
                : TextInputType.emailAddress,
            textInputAction: TextInputAction.send,
            autofillHints: <String>[
              if (widget.phone)
                AutofillHints.telephoneNumber
              else
                AutofillHints.email,
            ],
            onChanged: _onChanged,
            onSubmitted: (_) => _send(),
          ),
          if (notice != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  notice,
                  style: typography.caption.copyWith(color: colors.stateDanger),
                ),
              ),
            ),
        ],
      ),
      actions: Button(
        label: l10n.emailRequestSend,
        expand: true,
        platform: platform,
        loading: state.isLoading,
        loadingLabel: l10n.emailRequestSending,
        onPressed: _send,
      ),
    );
  }
}
