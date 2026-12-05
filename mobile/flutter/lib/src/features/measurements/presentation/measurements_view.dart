import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:material_ui/material_ui.dart';

/// One row of [MeasurementsView]: a measure, its canonical cm value, the
/// Verify chip for a low-confidence read, the edit pencil and the row tap.
typedef MeasurementEntry = ({
  String name,
  double valueCm,
  bool verify,
  VoidCallback? onEdit,
  VoidCallback? onTap,
});

/// Measurements layout of Figma `Measurements` (27:293, 37:516): Large Title
/// header with a trailing link, the confidence read-out, the column header,
/// the scrolling list of Measurement Rows and the action buttons. The
/// capture result and the vault are this one layout.
class MeasurementsView extends StatelessWidget {
  const MeasurementsView({
    required this.title,
    required this.eyebrow,
    required this.heading,
    required this.entries,
    required this.onBack,
    this.trailingLabel,
    this.onTrailing,
    this.readout,
    this.footer,
    this.actions,
    this.animate = false,
    super.key,
  });

  final String title;
  final String eyebrow;
  final String heading;
  final List<MeasurementEntry> entries;
  final VoidCallback onBack;

  /// The header's trailing text action ("History").
  final String? trailingLabel;
  final VoidCallback? onTrailing;

  /// The Confidence / freshness read-out under the header.
  final Widget? readout;

  /// Scrolls with the list, after the last row.
  final Widget? footer;

  /// Pinned under the list.
  final Widget? actions;

  /// Rows rise in one after another (the capture result).
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      children: <Widget>[
        AppHeader(
          style: AppHeaderStyle.largeTitle,
          title: title,
          eyebrow: eyebrow,
          heading: heading,
          onBack: onBack,
          backLabel: l10n.captureBack,
          trailing: trailingLabel == null
              ? null
              : AppHeaderAction(label: trailingLabel!, onPressed: onTrailing),
        ),
        if (readout != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s8,
              AppSpaceTokens.s20,
              AppSpaceTokens.s8,
            ),
            child: readout,
          ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s20,
            vertical: AppSpaceTokens.s4,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(
                child: Text(
                  l10n.resultsColumnMeasurement,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  l10n.resultsColumnUnits,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            children: <Widget>[
              for (var i = 0; i < entries.length; i++)
                if (animate && !reduceMotion)
                  _RiseIn(
                    delay: Duration(milliseconds: 60 * (i < 8 ? i : 8)),
                    child: _Row(entry: entries[i]),
                  )
                else
                  _Row(entry: entries[i]),
              if (footer != null) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s12),
                footer!,
                const SizedBox(height: AppSpaceTokens.s12),
              ],
            ],
          ),
        ),
        if (actions != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s8,
              AppSpaceTokens.s20,
              AppSpaceTokens.s4,
            ),
            child: actions,
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry});

  final MeasurementEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = humanizeMeasureName(entry.name);
    final row = AppMeasurementRow(
      label: label,
      inches: formatCm(entry.valueCm),
      centimetres: formatCm(entry.valueCm, MeasureUnit.cm),
      verify: entry.verify,
      verifyLabel: entry.verify ? l10n.resultsVerify : null,
      onEdit: entry.onEdit,
      editLabel: entry.onEdit == null ? null : l10n.resultsEdit(label),
    );
    final onTap = entry.onTap;
    if (onTap == null) return row;
    return AppPressable(
      onPressed: onTap,
      semanticLabel: label,
      builder: (context, state) => Stack(
        children: <Widget>[
          row,
          ...appControlOverlays(
            context,
            state,
            radius: BorderRadius.circular(
              Theme.of(context).extension<AppRadii>()!.md,
            ),
          ),
        ],
      ),
    );
  }
}

class _RiseIn extends StatefulWidget {
  const _RiseIn({required this.delay, required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<_RiseIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _t;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _timer = Timer(widget.delay, () {
      if (mounted) unawaited(_controller.forward());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = Theme.of(context).extension<AppMotion>()!;
    _controller.duration = motion.entrance;
    _t = CurvedAnimation(parent: _controller, curve: motion.standardEasing);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    return AnimatedBuilder(
      animation: t,
      builder: (context, child) => Opacity(
        opacity: t.value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}
