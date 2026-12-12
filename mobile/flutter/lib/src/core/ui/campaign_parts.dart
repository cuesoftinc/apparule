import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Spend Bar` State axis (285:3048).
enum SpendBarState { active, nearLimit, used, paused }

/// SpendBar — the Figma `Spend Bar` (285:3048): "₦8,400 of ₦12,500 spent",
/// the percentage and a 6 px track. Full spend is not Danger (D91): Near
/// Limit and Used use the orange, Paused the grey. Money and the
/// percentage arrive formatted.
class SpendBar extends StatelessWidget {
  const SpendBar({
    required this.spentLabel,
    required this.percentLabel,
    required this.fraction,
    this.state = SpendBarState.active,
    super.key,
  });

  final String spentLabel;
  final String percentLabel;
  final double fraction;
  final SpendBarState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final fill = switch (state) {
      SpendBarState.active => colors.accentDefault,
      SpendBarState.nearLimit || SpendBarState.used => colors.stateTight,
      SpendBarState.paused => colors.lineStrong,
    };
    return Semantics(
      label: '$spentLabel, $percentLabel',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  spentLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.label.copyWith(color: colors.textPrimary),
                ),
              ),
              Text(
                percentLabel,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s6),
          Container(
            height: 6,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.lineHairline,
              borderRadius: BorderRadius.circular(AppRadiusTokens.full),
            ),
            child: FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: fraction.clamp(0, 1),
              child: ColoredBox(color: fill),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Figma `Daily Chart` Kind axis (285:3102).
enum DailyChartKind { bars, empty }

/// DailyChart — the Figma `Daily Chart` (285:3102): reach per day as
/// rounded bars drawn by a painter (no chart package), the selected day in
/// accent and the rest in the tint, with a weekday letter under each. The
/// caption under the title names the selected day.
class DailyChart extends StatelessWidget {
  const DailyChart({
    required this.title,
    required this.caption,
    required this.values,
    required this.labels,
    required this.selected,
    this.kind = DailyChartKind.bars,
    this.emptyLabel,
    this.onSelect,
    this.height = 160,
    super.key,
  });

  final String title;
  final String caption;

  /// The bars' height; an iPad page gives the chart the room it has.
  final double height;

  /// One value per bar; [labels] has the same length.
  final List<int> values;
  final List<String> labels;
  final int selected;
  final DailyChartKind kind;

  /// The line of an empty chart; null reads "No data yet" in the app's
  /// language.
  final String? emptyLabel;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final empty = kind == DailyChartKind.empty;
    // A day with nothing is a flat bar; a week of nothing never divides by 0.
    final peak = values.fold<int>(0, (a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: type.bodyStrong.copyWith(color: colors.textPrimary)),
        Text(
          caption,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        SizedBox(
          height: height,
          child: empty
              ? Center(
                  child: Text(
                    emptyLabel ?? context.l10n.adsNoDataYet,
                    style: type.body.copyWith(color: colors.textSecondary),
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (var i = 0; i < values.length; i++)
                      Expanded(
                        child: AppTapArea(
                          onPressed: onSelect == null
                              ? null
                              : () => onSelect!(i),
                          radius: BorderRadius.circular(context.appRadii.sm),
                          semanticLabel: '${labels[i]}, ${values[i]}',
                          selected: i == selected,
                          dim: false,
                          builder: (context, state) => Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              Expanded(
                                child: CustomPaint(
                                  size: const Size(double.infinity, 120),
                                  painter: _BarPainter(
                                    fraction: peak == 0 ? 0 : values[i] / peak,
                                    color: i == selected
                                        ? colors.accentDefault
                                        : colors.accentTint,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpaceTokens.s8),
                              Text(
                                labels[i],
                                style: type.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 20.0;
    final height = (size.height * fraction).clamp(8.0, size.height);
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        (size.width - barWidth) / 2,
        size.height - height,
        barWidth,
        height,
      ),
      const Radius.circular(8),
    );
    canvas.drawRRect(rect, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction || old.color != color;
}

/// The Figma `Estimate Card` State axis (285:3273).
enum EstimateState { defaultState, loading, belowMinimum }

/// EstimateCard — the Figma `Estimate Card` (285:3273): the audience
/// estimate for a budget. Default shows the reach range, Loading a
/// skeleton, Below Minimum the minimum budget in plain words.
class EstimateCard extends StatelessWidget {
  const EstimateCard({
    required this.state,
    required this.title,
    this.reach,
    this.detail,
    this.belowMinimum,
    super.key,
  });

  final EstimateState state;
  final String title;

  /// `1.2k to 3.4k people`.
  final String? reach;
  final String? detail;
  final String? belowMinimum;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final below = state == EstimateState.belowMinimum;
    return Container(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      decoration: BoxDecoration(
        color: below ? colors.stateTightTint : colors.bgRaised,
        borderRadius: BorderRadius.circular(context.appRadii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                below ? AppIcons.alert : AppIcons.target,
                size: AppIconTokens.small,
                color: below ? colors.stateTight : colors.textSecondary,
              ),
              const SizedBox(width: AppSpaceTokens.s6),
              Text(
                title,
                style: type.label.copyWith(
                  color: below ? colors.stateTight : colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          if (state == EstimateState.loading) ...<Widget>[
            Container(
              height: 24,
              width: 160,
              decoration: BoxDecoration(
                color: colors.lineHairline,
                borderRadius: BorderRadius.circular(AppRadiusTokens.sm),
              ),
            ),
            const SizedBox(height: AppSpaceTokens.s8),
            Container(
              height: 12,
              width: 220,
              decoration: BoxDecoration(
                color: colors.lineHairline,
                borderRadius: BorderRadius.circular(AppRadiusTokens.full),
              ),
            ),
          ] else if (below)
            Text(
              belowMinimum ?? '',
              style: type.body.copyWith(color: colors.textPrimary),
            )
          else ...<Widget>[
            Text(
              reach ?? '',
              style: type.heading.copyWith(color: colors.textPrimary),
            ),
            if (detail != null)
              Text(
                detail!,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
          ],
        ],
      ),
    );
  }
}

/// The Figma `Review Result Card` Result axis (285:3296).
enum ReviewResult { inReview, approved, rejected }

/// ReviewResultCard — the Figma `Review Result Card` (285:3296): what
/// happened to a submitted ad. In Review says it is being checked, Approved
/// that it is scheduled or live, Rejected lists the [reasons] and offers
/// Edit and Resubmit. The refund copy follows D76 (within 1 business day).
class ReviewResultCard extends StatelessWidget {
  const ReviewResultCard({
    required this.result,
    required this.title,
    required this.body,
    this.reasons = const <String>[],
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final ReviewResult result;
  final String title;
  final String body;
  final List<String> reasons;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final (Color tint, Color ink, IconData glyph) = switch (result) {
      ReviewResult.inReview => (
        colors.accentTint,
        colors.accentPressed,
        AppIcons.clock,
      ),
      ReviewResult.approved => (
        colors.stateFitsTint,
        colors.stateFits,
        AppIcons.circleCheck,
      ),
      ReviewResult.rejected => (
        colors.stateTightTint,
        colors.stateTight,
        AppIcons.alert,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(context.appRadii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(glyph, size: AppIconTokens.sm, color: ink),
              const SizedBox(width: AppSpaceTokens.s8),
              Expanded(
                child: Text(
                  title,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s4),
          Text(body, style: type.body.copyWith(color: colors.textPrimary)),
          for (final reason in reasons)
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('•  ', style: type.body.copyWith(color: ink)),
                  Expanded(
                    child: Text(
                      reason,
                      style: type.body.copyWith(color: colors.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          if (actionLabel != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            Button(
              label: actionLabel!,
              onPressed: onAction,
              kind: ButtonKind.secondary,
              expand: true,
            ),
          ],
        ],
      ),
    );
  }
}
