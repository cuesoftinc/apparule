import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `StatusPill` set's `status` axis (47:135) — the 10 order
/// states plus the vault freshness ladder ([Decided 2026-07-16] mapping).
enum StatusPillValue {
  requested,
  quoted,
  paid,
  inProgress,
  shipped,
  delivered,
  refunded,
  declined,
  disputed,
  cancelled,
  fresh,
  aging,
  stale;

  /// Pill labels are Title Case, as the Figma badges are ("Fits You").
  String label(AppLocalizations l10n) => switch (this) {
    StatusPillValue.requested => l10n.uiAStatusRequested,
    StatusPillValue.quoted => l10n.uiAStatusQuoted,
    StatusPillValue.paid => l10n.uiAStatusPaid,
    StatusPillValue.inProgress => l10n.uiAStatusInProgress,
    StatusPillValue.shipped => l10n.uiAStatusShipped,
    StatusPillValue.delivered => l10n.uiAStatusDelivered,
    StatusPillValue.refunded => l10n.uiAStatusRefunded,
    StatusPillValue.declined => l10n.uiAStatusDeclined,
    StatusPillValue.disputed => l10n.uiAStatusDisputed,
    StatusPillValue.cancelled => l10n.uiAStatusCancelled,
    StatusPillValue.fresh => l10n.uiAStatusFresh,
    StatusPillValue.aging => l10n.uiAStatusAging,
    StatusPillValue.stale => l10n.uiAStatusStale,
  };
}

/// StatusPill — an order-state or freshness pill in the Figma `Badge`
/// language (the Figma file draws no order states): a borderless 24 px pill
/// on the state's tint token with a Label-style label in the state colour.
/// Status changes pulse once (scale 1, 1.06, 1) with a colour crossfade.
class StatusPill extends StatefulWidget {
  const StatusPill({required this.status, super.key});

  final StatusPillValue status;

  @override
  State<StatusPill> createState() => _StatusPillState();
}

class _StatusPillState extends State<StatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _scale = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem(tween: Tween(begin: 1, end: 1.06), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 1.06, end: 1), weight: 1),
    ]).animate(_pulse);
  }

  @override
  void didUpdateWidget(StatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    // MI-14: pulse once when the status value changes.
    if (oldWidget.status != widget.status &&
        !MediaQuery.disableAnimationsOf(context)) {
      unawaited(_pulse.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final motion = theme.extension<AppMotion>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    // Quoted and shipped read the accent, paid and delivered the fits
    // green, in progress, refunded and aging the tight amber, declined and
    // disputed the danger red; requested, cancelled and stale stay quiet.
    final (Color tint, Color label) = switch (widget.status) {
      StatusPillValue.quoted ||
      StatusPillValue.shipped ||
      StatusPillValue.fresh => (colors.accentTint, colors.accentPressed),
      StatusPillValue.paid ||
      StatusPillValue.delivered => (colors.stateFitsTint, colors.stateFits),
      StatusPillValue.inProgress ||
      StatusPillValue.refunded ||
      StatusPillValue.aging => (colors.stateTightTint, colors.stateTight),
      StatusPillValue.declined || StatusPillValue.disputed => (
        colors.stateDanger.withValues(alpha: 0.14),
        colors.stateDanger,
      ),
      StatusPillValue.requested ||
      StatusPillValue.cancelled ||
      StatusPillValue.stale => (colors.bgRaised, colors.textSecondary),
    };

    return ScaleTransition(
      scale: _scale,
      child: AnimatedContainer(
        duration: motion.base,
        curve: motion.standardEasing,
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radii.full),
          color: tint,
        ),
        child: Text(
          widget.status.label(context.l10n),
          maxLines: 1,
          style: typography.label.copyWith(color: label),
        ),
      ),
    );
  }
}
