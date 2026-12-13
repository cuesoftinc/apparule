import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:material_ui/material_ui.dart';

/// MeasurementsSkeleton — the loading layout of `MeasurementsView`, block for
/// block: the large-title header with its trailing action and the held
/// eyebrow line, the page's [top] block, the read-out card, the unit switch,
/// [rows] measurement rows, the accuracy note, the consent note and links and
/// the round actions ending the list. The vault, the Measure tab and a
/// client's page load into it.
class MeasurementsSkeleton extends StatelessWidget {
  const MeasurementsSkeleton({
    required this.title,
    required this.heading,
    this.onBack,
    this.top,
    this.showAction = true,
    this.rows = 12,
    super.key,
  });

  final String title;
  final String heading;

  /// Null where the pane beside carries the window's one back.
  final VoidCallback? onBack;

  /// Drawn first in the scrolling list (the iPad body band, a client's card).
  final Widget? top;

  /// The header's trailing text action.
  final bool showAction;

  final int rows;

  static const List<double> _labels = <double>[
    130,
    60,
    100,
    90,
    110,
    50,
    140,
    120,
    100,
    80,
    130,
    90,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final type = context.appType;
    final wide = isYouWide(context);
    const side = EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20);
    final rowWidgets = <Widget>[
      for (var i = 0; i < rows; i++)
        AppMeasurementRowSkeleton(labelWidth: _labels[i % _labels.length]),
    ];
    return ExcludeSemantics(
      child: Column(
        children: <Widget>[
          AppHeader(
            style: AppHeaderStyle.largeTitle,
            title: title,
            eyebrow: ' ',
            heading: heading,
            onBack: onBack,
            backLabel: l10n.captureBack,
            trailing: showAction
                ? const Skeleton.block(width: 56, height: 20)
                : null,
          ),
          Expanded(
            child: ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              children: <Widget>[
                ?top,
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s8,
                    AppSpaceTokens.s20,
                    0,
                  ),
                  child: AppFitReadoutSkeleton(),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s12,
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s4,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Skeleton.block(width: 101, height: 44, round: true),
                  ),
                ),
                if (wide)
                  Padding(
                    padding: side,
                    child: YouColumns(
                      minColumn: 280,
                      maxColumns: 2,
                      children: rowWidgets,
                    ),
                  )
                else
                  for (final row in rowWidgets)
                    Padding(padding: side, child: row),
                const SizedBox(height: AppSpaceTokens.s12),
                Padding(
                  padding: side,
                  child: SkeletonText(style: type.caption, lines: 2),
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                Padding(
                  padding: side,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SkeletonText(style: type.caption, lines: 3),
                      const SizedBox(height: AppSpaceTokens.s8),
                      SkeletonText(style: type.body, width: 220),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s8,
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s24,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpaceTokens.s16,
                    children: <Widget>[
                      Skeleton.block(width: 48, height: 48, round: true),
                      Skeleton.block(width: 48, height: 48, round: true),
                      Skeleton.block(width: 48, height: 48, round: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
