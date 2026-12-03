import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_view_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The emailed-code sign-in on C1 (web sibling `EmailCodeForm.tsx`): the
/// address, then the six-digit code. The API answers the same for any
/// address, so the second step never says whether an account exists. The
/// router redirect takes over once the repository lands a session.
class EmailCodeForm extends ConsumerStatefulWidget {
  const EmailCodeForm({super.key});

  @override
  ConsumerState<EmailCodeForm> createState() => _EmailCodeFormState();
}

class _EmailCodeFormState extends ConsumerState<EmailCodeForm> {
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp _codeShape = RegExp(r'^\d{6}$');

  final TextEditingController _email = TextEditingController();
  final TextEditingController _code = TextEditingController();
  Timer? _timer;
  bool _codeStep = false;
  int _resendIn = 0;
  String? _formatError;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _address => _email.text.trim();

  Future<void> _send() async {
    final l10n = context.l10n;
    if (_address.length > 254 || !_emailShape.hasMatch(_address)) {
      setState(() => _formatError = l10n.signInErrorEmailFormat);
      return;
    }
    setState(() => _formatError = null);
    final sent = await ref
        .read(signInViewModelProvider.notifier)
        .requestEmailCode(_address);
    if (sent == null || !mounted) return;
    _code.clear();
    _startCountdown(sent.resendAfter.inSeconds);
    setState(() => _codeStep = true);
  }

  Future<void> _verify() async {
    final l10n = context.l10n;
    if (!_codeShape.hasMatch(_code.text)) {
      setState(() => _formatError = l10n.signInErrorCodeFormat);
      return;
    }
    setState(() => _formatError = null);
    await ref
        .read(signInViewModelProvider.notifier)
        .verifyEmailCode(_address, _code.text);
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

  void _useDifferentEmail() {
    _timer?.cancel();
    _code.clear();
    setState(() {
      _codeStep = false;
      _resendIn = 0;
      _formatError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final spacing = theme.extension<AppSpacing>()!;
    final typography = theme.extension<AppTypography>()!;
    final busy = ref.watch(signInViewModelProvider).isLoading;

    OutlineInputBorder border() => OutlineInputBorder(
      borderRadius: BorderRadius.circular(radii.card),
      borderSide: BorderSide(color: colors.border),
    );
    InputDecoration decoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: typography.body14.copyWith(color: colors.text2),
      isDense: true,
      filled: true,
      fillColor: colors.bgElev,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(),
      enabledBorder: border(),
    );
    final fieldStyle = typography.body14.copyWith(color: colors.text);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_codeStep) ...<Widget>[
          Text(
            l10n.signInCodeSentTo(_address),
            style: typography.caption13.copyWith(color: colors.text2),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: spacing.s2),
          Semantics(
            label: l10n.signInCodeLabel,
            textField: true,
            child: TextField(
              controller: _code,
              enabled: !busy,
              style: fieldStyle,
              decoration: decoration(l10n.signInCodeHint),
              keyboardType: TextInputType.number,
              autofillHints: const <String>[AutofillHints.oneTimeCode],
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onSubmitted: (_) => _verify(),
            ),
          ),
        ] else
          Semantics(
            label: l10n.signInEmailLabel,
            textField: true,
            child: TextField(
              controller: _email,
              enabled: !busy,
              style: fieldStyle,
              decoration: decoration(l10n.signInEmailHint),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const <String>[AutofillHints.email],
              onSubmitted: (_) => _send(),
            ),
          ),
        if (_formatError != null) ...<Widget>[
          SizedBox(height: spacing.s2),
          Semantics(
            liveRegion: true,
            child: Text(
              _formatError!,
              style: typography.caption13.copyWith(color: colors.error),
              textAlign: TextAlign.center,
            ),
          ),
        ],
        SizedBox(height: spacing.s3),
        Button(
          label: _codeStep
              ? l10n.signInVerifyCode
              : l10n.signInContinueWithEmail,
          kind: ButtonKind.quiet,
          loading: busy,
          expand: true,
          onPressed: _codeStep ? _verify : _send,
        ),
        if (_codeStep) ...<Widget>[
          SizedBox(height: spacing.s2),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Button(
                label: l10n.signInUseDifferentEmail,
                kind: ButtonKind.link,
                size: ButtonSize.sm,
                onPressed: busy ? null : _useDifferentEmail,
              ),
              Button(
                label: _resendIn > 0
                    ? l10n.signInSendNewCodeIn(_resendIn)
                    : l10n.signInSendNewCode,
                kind: ButtonKind.link,
                size: ButtonSize.sm,
                onPressed: busy || _resendIn > 0 ? null : _send,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
