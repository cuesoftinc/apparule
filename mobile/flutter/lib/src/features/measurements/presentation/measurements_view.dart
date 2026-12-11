import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/core/ui/floating_bar_host.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/presentation/measure_body_panel.dart'
    show MeasureStage;
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:material_ui/material_ui.dart';

/// One row of [MeasurementsView]: a measure, its canonical cm value, the
/// Verify dot for a low-confidence read and the tap that opens the measure.
typedef MeasurementEntry = ({
  String name,
  double valueCm,
  bool verify,
  VoidCallback? onTap,
});

/// The status read-out over a set of [measurements], one rule for the
/// capture result and the vault on every width (web `confidence-summary`
/// parity): any field to verify is the status, so a value marked Verify
/// never sits under a settled status; with none, the [settled] status.
AppFitReadout measurementsStatus(
  BuildContext context, {
  required Iterable<Measurement> measurements,
  required ({AppFit fit, String title, String detail}) settled,
}) {
  final l10n = context.l10n;
  final verify = measurements.where(needsVerify).length;
  if (verify == 0) {
    return AppFitReadout(
      wrap: true,
      fit: settled.fit,
      title: settled.title,
      detail: settled.detail,
    );
  }
  return AppFitReadout(
    wrap: true,
    fit: AppFit.tight,
    title: verify == 1 ? l10n.resultsVerifyOne : l10n.resultsVerifyMany(verify),
    detail: l10n.resultsVerifyDetail,
  );
}

/// Measurements layout of Figma `Measurements` (27:293, 37:516): the inline
/// header with its trailing action and the page lead, the confidence
/// read-out, the Women and Men switch with the in and cm switch, the scrolling
/// list of Measurement Rows (a value and a chevron each) and the pinned
/// action. The capture result and the vault are this one layout.
class MeasurementsView extends StatefulWidget {
  const MeasurementsView({
    required this.title,
    required this.heading,
    required this.entries,
    required this.onBack,
    this.eyebrow,
    this.trailingLabel,
    this.onTrailing,
    this.readout,
    this.template,
    this.onTemplateChanged,
    this.initialUnit = MeasureUnit.inch,
    this.onUnitChanged,
    this.footer,
    this.actions,
    this.actionsBuilder,
    this.top,
    this.stage,
    this.footerBuilder,
    this.animate = false,
    this.floatActions = false,
    super.key,
  });

  /// Drawn first in the scrolling list, above the read-out and the unit
  /// switch, which then scroll with it (the iPad portrait vault's 3D body).
  final Widget? top;

  /// On a phone, the body fills the room under a compact header and the
  /// readout, switches, rows and [footerBuilder] ride in a sheet pulled up
  /// over it; the actions stay pinned in one row under both.
  final Widget? stage;

  /// Like [footer], drawn for the unit the rows show now; wins over it.
  final Widget Function(MeasureUnit unit)? footerBuilder;

  final String title;

  /// The page lead under the header; the expanded frames carry it on the 3D
  /// body pane beside the list, so the list's header stands alone.
  final String? eyebrow;
  final String heading;
  final List<MeasurementEntry> entries;

  /// Null where the pane beside it carries the window's one back.
  final VoidCallback? onBack;

  /// The header's trailing text action ("Help" on iOS, "History" on Android).
  final String? trailingLabel;
  final VoidCallback? onTrailing;

  /// The Confidence / freshness read-out under the header.
  final Widget? readout;

  /// The template the rows come from; the Women and Men switch is drawn only
  /// when [onTemplateChanged] is set.
  final MeasurementTemplate? template;
  final ValueChanged<MeasurementTemplate>? onTemplateChanged;

  /// The unit the rows open in, and the listener for the in and cm switch.
  final MeasureUnit initialUnit;
  final ValueChanged<MeasureUnit>? onUnitChanged;

  /// Scrolls with the list, after the last row.
  final Widget? footer;

  /// Pinned under the list.
  final Widget? actions;

  /// Pinned under the list, drawn for the unit the rows show now; wins over
  /// [actions].
  final Widget Function(MeasureUnit unit)? actionsBuilder;

  /// Float [actions] in a `FloatingActionBar` over the foot of the list on a
  /// phone, instead of pinning them under it; a screen with no tab bar under
  /// it sets this.
  final bool floatActions;

  /// Rows rise in one after another (the capture result).
  final bool animate;

  @override
  State<MeasurementsView> createState() => _MeasurementsViewState();
}

class _MeasurementsViewState extends State<MeasurementsView> {
  late MeasureUnit _unit = widget.initialUnit;

  /// [child] at the list's 20 px sides, when the list itself has none.
  Widget _side(Widget child, {bool when = true}) => when
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
          child: child,
        )
      : child;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final template = widget.template;
    final onTemplate = widget.onTemplateChanged;
    final entries = widget.entries;

    final readout = widget.readout == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s8,
              AppSpaceTokens.s20,
              0,
            ),
            child: widget.readout,
          );
    final switches = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        AppSpaceTokens.s4,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          if (template != null && onTemplate != null)
            AppSegmentedControl<MeasurementTemplate>(
              segments: <(MeasurementTemplate, String)>[
                (MeasurementTemplate.women, l10n.manualTemplateWomenShort),
                (MeasurementTemplate.men, l10n.manualTemplateMenShort),
              ],
              selected: template,
              onChanged: onTemplate,
            )
          else
            const SizedBox.shrink(),
          AppSegmentedControl<MeasureUnit>(
            segments: <(MeasureUnit, String)>[
              (MeasureUnit.inch, l10n.resultsUnitIn),
              (MeasureUnit.cm, l10n.resultsUnitCm),
            ],
            selected: _unit,
            onChanged: (unit) {
              setState(() => _unit = unit);
              widget.onUnitChanged?.call(unit);
            },
          ),
        ],
      ),
    );
    final top = widget.top;
    final rows = <Widget>[
      for (var i = 0; i < entries.length; i++)
        if (widget.animate && !reduceMotion)
          _RiseIn(
            delay: Duration(milliseconds: 60 * (i < 8 ? i : 8)),
            child: _Row(entry: entries[i], unit: _unit),
          )
        else
          _Row(entry: entries[i], unit: _unit),
    ];

    final actions = widget.actionsBuilder?.call(_unit) ?? widget.actions;
    final inline = actions != null && isYouWide(context);
    final floating = widget.floatActions && actions != null && !inline;
    final footer = widget.footerBuilder?.call(_unit) ?? widget.footer;
    final stage = widget.stage;
    if (stage != null && !isYouWide(context)) {
      return _StageLayout(
        title: widget.title,
        eyebrow: widget.eyebrow,
        heading: widget.heading,
        stage: stage,
        sheetChildren: <Widget>[
          ?readout,
          switches,
          for (final row in rows) _side(row),
          const SizedBox(height: AppSpaceTokens.s12),
          _side(const AccuracyDisclaimer()),
          if (footer != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            _side(footer),
            const SizedBox(height: AppSpaceTokens.s12),
          ],
        ],
        actions: actions,
      );
    }
    final column = Column(
      children: <Widget>[
        if (stage != null)
          // A body stage on a wide window: the compact bar, with the
          // freshness line under it, instead of the large title band.
          Column(
            children: <Widget>[
              AppHeader(title: widget.title),
              if (widget.eyebrow != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s20,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      widget.eyebrow!,
                      style: context.appType.caption.copyWith(
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          )
        else
          AppHeader(
            style: AppHeaderStyle.largeTitle,
            title: widget.title,
            eyebrow: context.windowClass.isExpanded ? null : widget.eyebrow,
            heading: widget.heading,
            onBack: widget.onBack,
            backLabel: l10n.captureBack,
            trailing: widget.trailingLabel == null
                ? null
                : AppHeaderAction(
                    label: widget.trailingLabel!,
                    onPressed: widget.onTrailing,
                  ),
          ),
        if (top == null) ...<Widget>[?readout, switches],
        // An iPad window: the buttons directly under the list (they stay at
        // the foot once the rows scroll), never pinned under a band of
        // ground (C84).
        Flexible(
          fit: inline ? FlexFit.loose : FlexFit.tight,
          child: Builder(
            builder: (context) => ListView(
              shrinkWrap: inline,
              // With [top] the read-out and the switches scroll too, at their
              // own sides; the other parts keep the list's 20.
              padding: _listPadding(context, top, floating),
              children: <Widget>[
                if (top != null) ...<Widget>[
                  if (stage != null) top else _side(top),
                  ?readout,
                  switches,
                ],
                // An iPad window: the rows in two columns where they fit.
                if (isYouWide(context))
                  _side(
                    YouColumns(minColumn: 280, maxColumns: 2, children: rows),
                    when: top != null,
                  )
                else
                  for (final row in rows) _side(row, when: top != null),
                const SizedBox(height: AppSpaceTokens.s12),
                _side(const AccuracyDisclaimer(), when: top != null),
                if (footer != null) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s12),
                  _side(footer, when: top != null),
                  const SizedBox(height: AppSpaceTokens.s12),
                ],
              ],
            ),
          ),
        ),
        if (actions != null && !floating)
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
    return floating
        ? FloatingBarHost(
            body: column,
            bar: FloatingActionBar(actions: <Widget>[actions]),
          )
        : column;
  }

  EdgeInsetsGeometry _listPadding(
    BuildContext context,
    Widget? top,
    bool floating,
  ) {
    final base = top == null
        ? const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20)
        : EdgeInsets.zero;
    return floating ? appScrollPadding(context, base) : base;
  }
}

/// Phone Measure layout: compact header, the body filling the room, a sheet
/// peeking at the foot (handle and heading) that pulls up over the body, and
/// one compact row of actions under it.
class _StageLayout extends StatelessWidget {
  const _StageLayout({
    required this.title,
    required this.heading,
    required this.stage,
    required this.sheetChildren,
    required this.actions,
    this.eyebrow,
  });

  final String title;
  final String? eyebrow;
  final String heading;
  final Widget stage;
  final List<Widget> sheetChildren;
  final Widget? actions;

  static const double _peek = 64;

  /// The room the Photo and 3D tabs and the photo note take around the stage.
  static const double _chrome = 160;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      children: <Widget>[
        AppHeader(title: title),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final peek = (_peek / box.maxHeight).clamp(0.05, 0.5);
              // The tabs (12 above, 44 high, 12 below) and the photo note
              // stay clear of the stage and the peek.
              final room = (box.maxHeight - _peek - _chrome).clamp(
                200.0,
                560.0,
              );
              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: MeasureStage(height: room, child: stage),
                    ),
                  ),
                  DraggableScrollableSheet(
                    initialChildSize: peek,
                    minChildSize: peek,
                    maxChildSize: 0.92,
                    snap: true,
                    builder: (context, controller) => DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.bgSurface,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(context.appRadii.lg),
                        ),
                        border: Border(
                          top: BorderSide(color: colors.lineHairline),
                        ),
                      ),
                      child: ListView(
                        controller: controller,
                        padding: EdgeInsets.zero,
                        children: <Widget>[
                          SizedBox(
                            height: _peek,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Container(
                                  width: 36,
                                  height: AppSpaceTokens.s4,
                                  decoration: BoxDecoration(
                                    color: colors.lineStrong,
                                    borderRadius: BorderRadius.circular(
                                      context.appRadii.full,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpaceTokens.s8),
                                Text(
                                  heading,
                                  style: type.bodyStrong.copyWith(
                                    color: colors.textPrimary,
                                  ),
                                ),
                                if (eyebrow != null)
                                  Text(
                                    eyebrow!,
                                    style: type.caption.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          ...sheetChildren,
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (actions != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s8,
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s8,
            ),
            child: actions,
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.unit});

  final MeasurementEntry entry;
  final MeasureUnit unit;

  @override
  Widget build(BuildContext context) {
    return AppMeasurementRow(
      label: humanizeMeasureName(entry.name, context.l10n),
      value: formatCm(entry.valueCm, unit),
      verify: entry.verify,
      verifyLabel: entry.verify ? context.l10n.resultsVerify : null,
      onPressed: entry.onTap,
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
