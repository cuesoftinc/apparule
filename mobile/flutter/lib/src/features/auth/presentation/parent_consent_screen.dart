import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings value of a 13 to 17 account's parent approval.
String parentConsentLabel(BuildContext context, ParentConsentStatus status) {
  final l10n = context.l10n;
  return switch (status.state) {
    ParentConsentState.approved => l10n.parentConsentApproved,
    ParentConsentState.declined => l10n.parentConsentDeclined,
    ParentConsentState.pending when status.expired => l10n.parentConsentExpired,
    ParentConsentState.pending => l10n.parentConsentWaiting,
  };
}

/// Settings · Parent Approval: where a 13 to 17 account's approval stands
/// (waiting, declined, link expired or approved), where the link went, and a
/// new link to the same or another parent or guardian until one approves.
class ParentConsentScreen extends ConsumerStatefulWidget {
  const ParentConsentScreen({super.key});

  @override
  ConsumerState<ParentConsentScreen> createState() =>
      _ParentConsentScreenState();
}

class _ParentConsentScreenState extends ConsumerState<ParentConsentScreen> {
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  final TextEditingController _email = TextEditingController();
  bool _seeded = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final l10n = context.l10n;
    final address = _email.text.trim();
    if (address.length > 254 || !_emailShape.hasMatch(address)) {
      setState(() => _error = l10n.signInErrorEmailFormat);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(ageConsentRepositoryProvider).sendParentConsent(address);
      ref.invalidate(parentConsentStatusProvider);
      showAppToastOn(
        messenger,
        l10n.parentConsentResent(address),
        kind: ToastKind.success,
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (apiErrorCode(error)) {
          'parent_email_own' => l10n.ageParentEmailOwn,
          _ when isRateLimited(error) => l10n.parentConsentTooSoon,
          _ => l10n.signInErrorGeneric,
        },
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final status = ref.watch(parentConsentStatusProvider);
    final value = status.value;
    if (!_seeded && value?.parentEmail != null) {
      _seeded = true;
      _email.text = value!.parentEmail!;
    }
    final canSend = value != null && value.waiting;

    return AppHeaderPage(
      surface: true,
      heading: l10n.parentConsentRow,
      backLabel: l10n.settingsBack,
      onBack: () => Navigator.of(context).pop(),
      body: switch (status) {
        AsyncData(value: final status?) => _ParentConsentBody(
          status: status,
          email: _email,
          error: _error,
          onChanged: () => setState(() => _error = null),
          onSubmit: _sending ? null : _send,
        ),
        AsyncData() => Center(
          child: StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.shieldCheck,
            title: l10n.parentConsentRow,
            body: l10n.parentConsentBannerApproved,
          ),
        ),
        AsyncError() => Center(
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.settingsLoadFailedTitle,
            body: l10n.settingsLoadFailedBody,
            actionLabel: l10n.settingsLoadFailedRetry,
            onAction: () => ref.invalidate(parentConsentStatusProvider),
          ),
        ),
        _ => const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: AppFlatSkeleton(),
        ),
      },
      actions: <Widget>[
        if (canSend)
          Button(
            label: l10n.parentConsentResend,
            expand: true,
            loading: _sending,
            onPressed: _sending ? null : _send,
          ),
      ],
    );
  }
}

class _ParentConsentBody extends StatelessWidget {
  const _ParentConsentBody({
    required this.status,
    required this.email,
    required this.error,
    required this.onChanged,
    required this.onSubmit,
  });

  final ParentConsentStatus status;
  final TextEditingController email;
  final String? error;
  final VoidCallback onChanged;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    String day(DateTime d) => DateFormat.yMMMd(locale).format(d.toLocal());
    final (tone, message) = switch (status.state) {
      ParentConsentState.approved => (
        BannerTone.success,
        l10n.parentConsentBannerApproved,
      ),
      ParentConsentState.declined => (
        BannerTone.warn,
        l10n.parentConsentBannerDeclined,
      ),
      ParentConsentState.pending when status.expired => (
        BannerTone.warn,
        l10n.parentConsentBannerExpired,
      ),
      ParentConsentState.pending when status.sentAt == null => (
        BannerTone.warn,
        l10n.parentConsentBannerNotSent,
      ),
      ParentConsentState.pending => (
        BannerTone.info,
        l10n.parentConsentBannerWaiting,
      ),
    };
    final sentAt = status.sentAt;
    final expiresAt = status.expiresAt;

    return ListView(
      padding: appScrollPadding(context, EdgeInsets.zero),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
          ),
          child: AppBanner(tone: tone, message: message),
        ),
        if (status.parentEmail != null && sentAt != null)
          AppFlatRow(
            icon: AppIcons.mail,
            title: l10n.parentConsentSentTo,
            detail: status.parentEmail,
            value: status.waiting && !status.expired && expiresAt != null
                ? l10n.parentConsentExpiresOn(day(expiresAt))
                : l10n.parentConsentSentOn(day(sentAt)),
            chevron: false,
          ),
        if (status.waiting) ...<Widget>[
          AppSectionHead(l10n.parentConsentResendSection),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s16,
              vertical: AppSpaceTokens.s8,
            ),
            child: AppTextField(
              label: l10n.ageParentEmailLabel,
              controller: email,
              hintText: l10n.ageParentEmailHint,
              helperText: l10n.parentConsentResendHelper,
              errorText: error,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.send,
              autofillHints: const <String>[AutofillHints.email],
              onChanged: (_) => onChanged(),
              onSubmitted: (_) => onSubmit?.call(),
            ),
          ),
        ],
      ],
    );
  }
}
