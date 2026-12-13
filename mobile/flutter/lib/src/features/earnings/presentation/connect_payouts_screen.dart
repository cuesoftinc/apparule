import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Payout Account for a designer paid through Stripe Connect (R39): no bank
/// form, the status Stripe last reported (not set up, pending, needs info,
/// active) and the actions that open Stripe's hosted onboarding, and once an
/// account exists its Express dashboard, in the browser. The status is read
/// again when the app comes back to the front.
class ConnectPayoutsScreen extends ConsumerStatefulWidget {
  const ConnectPayoutsScreen({super.key});

  @override
  ConsumerState<ConnectPayoutsScreen> createState() =>
      _ConnectPayoutsScreenState();
}

class _ConnectPayoutsScreenState extends ConsumerState<ConnectPayoutsScreen>
    with WidgetsBindingObserver {
  bool _opening = false;
  bool _openingDashboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(connectStatusProvider);
    }
  }

  Future<void> _open() async {
    setState(() => _opening = true);
    try {
      final uri = await ref
          .read(earningsRepositoryProvider)
          .startConnectOnboarding();
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      if (mounted) {
        showAppToast(
          context,
          context.l10n.connectOpenError,
          kind: ToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openDashboard() async {
    setState(() => _openingDashboard = true);
    try {
      final uri = await ref
          .read(earningsRepositoryProvider)
          .connectDashboardLink();
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      if (mounted) {
        showAppToast(
          context,
          context.l10n.connectOpenError,
          kind: ToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _openingDashboard = false);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      const EarningsRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final status = ref.watch(connectStatusProvider);
    final Widget body = switch (status) {
      AsyncData(:final value) => _Loaded(
        status: value,
        opening: _opening,
        openingDashboard: _openingDashboard,
        onOpen: _open,
        onOpenDashboard: _openDashboard,
        onDone: _back,
      ),
      AsyncError() => StateMessage(
        kind: StateMessageKind.error,
        icon: AppIcons.alert,
        title: l10n.connectStatusErrorTitle,
        body: l10n.payoutBanksErrorBody,
        actionLabel: l10n.payoutBanksErrorCta,
        onAction: () => ref.invalidate(connectStatusProvider),
      ),
      _ => const _Loading(),
    };
    return AppScreen(
      heading: l10n.payoutTitle,
      subtitle: l10n.connectIntro,
      onBack: _back,
      backLabel: l10n.screenBackLabel,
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
          children: <Widget>[body],
        ),
      ),
    );
  }
}

/// The loaded layout: the status row with its badge, and the action.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const AppSurface(
    child: Row(
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Skeleton.block(width: 36, height: 36, round: true),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Skeleton.block(width: 120, height: 12),
            Skeleton.block(width: 220, height: 12),
          ],
        ),
      ],
    ),
  );
}

class _Loaded extends StatelessWidget {
  const _Loaded({
    required this.status,
    required this.opening,
    required this.openingDashboard,
    required this.onOpen,
    required this.onOpenDashboard,
    required this.onDone,
  });

  final ConnectStatus status;
  final bool opening;
  final bool openingDashboard;
  final VoidCallback onOpen;
  final VoidCallback onOpenDashboard;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (label, line, action) = switch (status.state) {
      ConnectState.none => (
        l10n.connectStateNone,
        l10n.connectLineNone,
        l10n.connectActionSetUp,
      ),
      ConnectState.pending => (
        l10n.connectStatePending,
        l10n.connectLinePending,
        l10n.connectActionContinue,
      ),
      ConnectState.needsInfo => (
        l10n.connectStateNeedsInfo,
        l10n.connectLineNeedsInfo,
        l10n.connectActionUpdate,
      ),
      ConnectState.active => (
        l10n.connectStateActive,
        l10n.connectLineActive,
        null,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        AppSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              AppInfoRow(
                icon: AppIcons.wallet,
                title: l10n.payoutTitle,
                detail: line,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppBadge(
                  label: label,
                  kind: status.state == ConnectState.active
                      ? AppBadgeKind.fitsYou
                      : AppBadgeKind.tight,
                ),
              ),
            ],
          ),
        ),
        if (action != null)
          Button(
            label: action,
            loading: opening,
            expand: true,
            onPressed: onOpen,
          )
        else
          Button(label: l10n.connectDone, expand: true, onPressed: onDone),
        if (status.state != ConnectState.none)
          Button(
            label: l10n.connectActionDashboard,
            kind: ButtonKind.secondary,
            loading: openingDashboard,
            expand: true,
            onPressed: onOpenDashboard,
          ),
      ],
    );
  }
}
