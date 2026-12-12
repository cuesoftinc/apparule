import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/code_input.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/resend_row.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/auth_exception.dart';
import 'package:apparule/src/features/auth/presentation/auth_error_copy.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/features/auth/presentation/email_sign_in_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Email Code · Entry and Error (Figma iOS 68:685 and 68:749, Android 69:730
/// and 69:793, Light and Dark): step 2 of 2, the six-digit code, the resend
/// row with its countdown, and the red error state. Back returns to the
/// address step, so the address can be changed.
class EmailCodeScreen extends ConsumerStatefulWidget {
  const EmailCodeScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<EmailCodeScreen> createState() => _EmailCodeScreenState();
}

class _EmailCodeScreenState extends ConsumerState<EmailCodeScreen> {
  static const int _codeLength = 6;

  final TextEditingController _code = TextEditingController();
  Timer? _timer;
  EmailCodeDraft? _draft;
  int _resendIn = 0;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(emailSignInDraftProvider);
    final draft = _draft;
    if (draft == null) {
      // No request behind this screen (a restored route): start over.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) const SignInRoute().go(context);
      });
    } else {
      _startCountdown(draft.sent.resendAfter.inSeconds);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    _resendIn = seconds;
    if (seconds <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _resendIn = _resendIn - 1);
      if (_resendIn <= 0) timer.cancel();
    });
  }

  String get _countdownLabel {
    final minutes = _resendIn ~/ 60;
    final seconds = (_resendIn % 60).toString().padLeft(2, '0');
    return context.l10n.emailCodeResendCountdown('$minutes:$seconds');
  }

  Future<void> _verify() async {
    if (_code.text.length != _codeLength) return;
    await ref
        .read(emailSignInViewModelProvider.notifier)
        .verifyCode(_code.text);
  }

  Future<void> _resend() async {
    final draft = _draft;
    if (draft == null) return;
    final sent = await ref
        .read(emailSignInViewModelProvider.notifier)
        .requestCode(draft.address, phone: draft.phone);
    if (!sent || !mounted) return;
    _code.clear();
    _draft = ref.read(emailSignInDraftProvider) ?? draft;
    setState(() => _startCountdown(_draft!.sent.resendAfter.inSeconds));
  }

  void _onChanged(String _) {
    ref.read(emailSignInViewModelProvider.notifier).clearError();
    setState(() {});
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
    final wrongCode =
        apiError is AuthException && apiError.code == AuthErrorCode.codeInvalid;
    final notice = apiError != null && !wrongCode
        ? authErrorCopy(l10n, apiError)
        : null;
    final draft = _draft;

    return AuthStepScaffold(
      header: AppHeader(
        platform: platform,
        title: l10n.emailCodeHeading,
        backLabel: l10n.signInBack,
        onBack: () => context.pop(),
      ),
      lead: AppPageLead(
        eyebrow: l10n.emailCodeEyebrow,
        subtitle: draft == null
            ? null
            : draft.phone
            ? l10n.phoneCodeSubtitle(draft.address)
            : l10n.emailCodeSubtitle(_unbroken(draft.address)),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          AppCodeInput(
            label: l10n.emailCodeLabel,
            controller: _code,
            helperText: draft?.phone ?? false
                ? l10n.phoneCodeHelper
                : l10n.emailCodeHelper,
            errorText: wrongCode
                ? (draft?.phone ?? false
                      ? l10n.phoneCodeError
                      : l10n.emailCodeError)
                : null,
            autofocus: true,
            onChanged: _onChanged,
          ),
          AppResendRow(
            prompt: l10n.emailCodeResendPrompt,
            resendLabel: l10n.emailCodeResend,
            countdownLabel: _resendIn > 0 ? _countdownLabel : null,
            onResend: state.isLoading ? null : _resend,
            platform: platform,
          ),
          if (notice != null)
            Semantics(
              liveRegion: true,
              child: Text(
                notice,
                textAlign: TextAlign.center,
                style: typography.caption.copyWith(color: colors.stateDanger),
              ),
            ),
        ],
      ),
      actions: Button(
        label: l10n.emailCodeVerify,
        expand: true,
        platform: platform,
        loading: state.isLoading,
        onPressed: _code.text.length == _codeLength ? _verify : null,
      ),
    );
  }
}

/// [address] with a word joiner after each hyphen and at sign, so it wraps
/// as one word instead of breaking inside the address.
String _unbroken(String address) =>
    address.replaceAllMapped(RegExp(r'[-@.]'), (m) => '\u2060${m[0]}\u2060');
