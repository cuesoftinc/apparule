import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/me_read_cache.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// A day as the parent's email and the web write it: 13 December 2026, in UTC.
String consentDay(DateTime day) =>
    DateFormat('d MMMM y', 'en_US').format(day.toUtc());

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

/// Parent Approval: where a 13 to 17 account's approval stands (waiting,
/// declined, link expired or approved), where the link went, and a new link
/// until a parent or guardian approves; the parent's name and address are
/// both sent with it. Once a parent declined, a new link goes only to that
/// parent.
///
/// [held] is the only screen of an account no parent has approved yet (the
/// router keeps it here): no way back into the app, and Help, Log Out and
/// Delete Account below. Otherwise it is the Settings page, in the detail
/// pane on an expanded window. It lists the parent's answers (the approved,
/// declined and expired notices, which a held account can still load), and
/// reads the approval and the notices again on pull and when the app comes
/// back to the front; a new notice reads the approval again.
class ParentConsentScreen extends ConsumerStatefulWidget {
  const ParentConsentScreen({this.held = false, super.key});

  final bool held;

  @override
  ConsumerState<ParentConsentScreen> createState() =>
      _ParentConsentScreenState();
}

class _ParentConsentScreenState extends ConsumerState<ParentConsentScreen>
    with WidgetsBindingObserver {
  static final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  static const int _nameMin = 2;
  static const int _nameMax = 80;

  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  bool _seeded = false;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref
        ..invalidate(parentConsentStatusProvider)
        ..invalidate(parentConsentNoticeListProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    MeReadCache.forgetAnswers();
    ref
      ..invalidate(parentConsentStatusProvider)
      ..invalidate(parentConsentNoticeListProvider);
    await ref.read(parentConsentStatusProvider.future).catchError((_) => null);
  }

  Future<void> _delete() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute<bool>(builder: (_) => const DeleteAccountScreen()),
        );
    if (confirmed ?? false) {
      showAppToastOn(
        messenger,
        l10n.accountDataDeletionRequested,
        kind: ToastKind.success,
      );
    }
  }

  void _back() {
    if (PaneBack.close(context)) return;
    if (context.canPop()) {
      context.pop();
    } else {
      const SettingsRoute().go(context);
    }
  }

  Future<void> _send() async {
    final l10n = context.l10n;
    final address =
        (ref.read(parentConsentStatusProvider).value?.declinedBy ?? _email.text)
            .trim();
    if (address.length > 254 || !_emailShape.hasMatch(address)) {
      setState(() => _error = l10n.signInErrorEmailFormat);
      return;
    }
    final name = _name.text.trim();
    if (name.length < _nameMin || name.length > _nameMax) {
      setState(() => _error = l10n.ageParentNameShort);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(ageConsentRepositoryProvider)
          .sendParentConsent(address, parentName: name);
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
          'parent_consent_declined' => l10n.parentConsentDeclinedOnly,
          _
              when error is RateLimitedError &&
                  error.reason == 'parent_consent_daily_limit' =>
            l10n.parentConsentDailyLimit,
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
    final notices =
        ref.watch(parentConsentNoticeListProvider).value ??
        const <AppNotification>[];
    final value = status.value;
    final seed = value?.declinedBy ?? value?.parentEmail;
    if (!_seeded && seed != null) {
      _seeded = true;
      _email.text = seed;
      _name.text = value?.parentName ?? '';
    }
    final canSend = value != null && value.waiting;

    final page = AppScreen(
      surface: true,
      heading: l10n.parentConsentRow,
      backLabel: l10n.settingsBack,
      onBack: widget.held ? null : _back,
      body: Builder(
        builder: (context) => switch (status) {
          AsyncData(value: final status?) => RefreshIndicator(
            onRefresh: _refresh,
            child: _ParentConsentBody(
              status: status,
              notices: notices,
              name: _name,
              email: _email,
              error: _error,
              held: widget.held,
              onChanged: () => setState(() => _error = null),
              onSubmit: _sending ? null : _send,
              onDelete: _delete,
              onSignOut: () =>
                  ref.read(settingsViewModelProvider.notifier).signOut(),
            ),
          ),
          AsyncData() => Center(
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: AppIcons.shieldCheck,
              title: l10n.parentConsentRow,
              body: l10n.parentConsentBannerApproved,
            ),
          ),
          AsyncError() when widget.held => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: appScrollPadding(context, EdgeInsets.zero),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpaceTokens.s24,
                ),
                child: StateMessage(
                  kind: StateMessageKind.error,
                  icon: AppIcons.alertCircle,
                  title: l10n.settingsLoadFailedTitle,
                  body: l10n.settingsLoadFailedBody,
                  actionLabel: l10n.settingsLoadFailedRetry,
                  onAction: () => ref.invalidate(parentConsentStatusProvider),
                ),
              ),
              ...heldRows(
                context,
                onSignOut: () =>
                    ref.read(settingsViewModelProvider.notifier).signOut(),
                onDelete: _delete,
              ),
            ],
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
          _ => AppFlatListSkeleton(items: _loadingItems()),
        },
      ),
      actions: <Widget>[
        if (canSend)
          Button(
            label: l10n.parentConsentResend,
            expand: true,
            loading: _sending,
            onPressed: _sending ? null : _send,
          ),
      ],
      actionPlacement: AppActionPlacement.footer,
    );
    // A held account's only screen fills the iPad window at the page
    // margins (C84); in Settings it is the detail pane's page.
    return widget.held ? YouInset(child: page) : page;
  }
}

class _ParentConsentBody extends StatelessWidget {
  const _ParentConsentBody({
    required this.status,
    required this.notices,
    required this.name,
    required this.email,
    required this.error,
    required this.held,
    required this.onChanged,
    required this.onSubmit,
    required this.onDelete,
    required this.onSignOut,
  });

  final ParentConsentStatus status;
  final List<AppNotification> notices;
  final TextEditingController name;
  final TextEditingController email;
  final String? error;
  final bool held;
  final VoidCallback onChanged;
  final VoidCallback? onSubmit;
  final VoidCallback onDelete;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
    final dateLine = status.waiting && !status.expired && expiresAt != null
        ? l10n.parentConsentExpiresOn(consentDay(expiresAt))
        : sentAt == null
        ? null
        : l10n.parentConsentSentOn(consentDay(sentAt));

    final declinedBy = status.declinedBy;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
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
        if (status.parentEmail case final address? when sentAt != null)
          // The address is the one fact the teen needs here: shown whole,
          // with the date on its own line under it, never squeezed.
          AppFlatRow(
            key: const ValueKey<String>('parent-consent-sent-to'),
            icon: AppIcons.mail,
            title: l10n.parentConsentSentTo,
            detail: <String>[
              ?status.parentName,
              address,
              ?dateLine,
            ].join('\n'),
            chevron: false,
          ),
        if (notices.isNotEmpty) ...<Widget>[
          AppSectionHead(l10n.parentConsentNoticesSection),
          for (final note in notices.take(5))
            AppFlatRow(
              key: ValueKey<String>('parent-consent-notice-${note.id}'),
              icon: switch (note.kind) {
                NotificationKind.parentConsentApproved => AppIcons.shieldCheck,
                NotificationKind.parentConsentDeclined => AppIcons.alertCircle,
                _ => AppIcons.clock,
              },
              title: note.text,
              detail: formatAgo(note.createdAt),
              chevron: false,
            ),
        ],
        if (status.waiting) ...<Widget>[
          AppSectionHead(l10n.parentConsentResendSection),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpaceTokens.s16,
              vertical: AppSpaceTokens.s8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s12,
              children: <Widget>[
                AppTextField(
                  label: l10n.ageParentNameLabel,
                  controller: name,
                  hintText: l10n.ageParentNameHint,
                  readOnly: declinedBy != null,
                  keyboardType: TextInputType.name,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: <TextInputFormatter>[
                    LengthLimitingTextInputFormatter(80),
                  ],
                  onChanged: (_) => onChanged(),
                ),
                AppTextField(
                  label: l10n.ageParentEmailLabel,
                  controller: email,
                  hintText: l10n.ageParentEmailHint,
                  helperText: declinedBy != null
                      ? l10n.parentConsentDeclinedOnly
                      : l10n.parentConsentResendHelper,
                  errorText: error,
                  readOnly: declinedBy != null,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.send,
                  autofillHints: const <String>[AutofillHints.email],
                  onChanged: (_) => onChanged(),
                  onSubmitted: (_) => onSubmit?.call(),
                ),
              ],
            ),
          ),
          const AppScreenTail(),
        ],
        if (held)
          ...heldRows(context, onSignOut: onSignOut, onDelete: onDelete),
      ],
    );
  }
}

/// Help, Log Out and Delete Account: the held screen always offers them, even
/// when the approval cannot be read (offline), so a held account is never
/// stranded.
List<Widget> heldRows(
  BuildContext context, {
  required VoidCallback onSignOut,
  required VoidCallback onDelete,
}) {
  final l10n = context.l10n;
  Future<bool> open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  return <Widget>[
    AppSectionHead(l10n.settingsHelpRow),
    AppFlatRow(
      icon: AppIcons.help,
      title: l10n.parentConsentContactSupport,
      onPressed: () => open(kSupportUrl),
    ),
    AppFlatRow(
      icon: AppIcons.link,
      title: l10n.helpTermsRow,
      onPressed: () => open(kTermsUrl),
    ),
    AppFlatRow(
      icon: AppIcons.lock,
      title: l10n.helpPrivacyRow,
      onPressed: () => open(kPrivacyUrl),
    ),
    AppSectionHead(l10n.settingsAccountSection),
    AppFlatRow(
      icon: AppIcons.arrowBack,
      title: l10n.accountDataLogOut,
      chevron: false,
      onPressed: onSignOut,
    ),
    AppFlatRow(
      icon: AppIcons.block,
      title: l10n.accountDataDelete,
      detail: l10n.accountDataDeleteMeta,
      destructive: true,
      plainIcon: true,
      onPressed: onDelete,
    ),
  ];
}

/// The loading drawing of the page: the banner, the sent-to row, the resend
/// head and its two fields, as an account waiting on approval is shown.
List<AppFlatSkeletonItem> _loadingItems() => <AppFlatSkeletonItem>[
  AppFlatSkeletonItem.block(height: 84),
  AppFlatSkeletonItem.row(
    detail: true,
    detailLines: 3,
    end: AppFlatSkeletonEnd.none,
  ),
  AppFlatSkeletonItem.head(),
  AppFlatSkeletonItem.field(bottom: AppSpaceTokens.s4 + AppSpaceTokens.s2),
  AppFlatSkeletonItem.field(
    helper: true,
    top: AppSpaceTokens.s4 + AppSpaceTokens.s2,
  ),
];
