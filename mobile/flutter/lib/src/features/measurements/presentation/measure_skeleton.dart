import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/measurement_row.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/stop_sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/measurements/presentation/measure_body_panel.dart';
import 'package:apparule/src/features/measurements/presentation/measure_geometry.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart'
    show TryOnTab;
import 'package:material_ui/material_ui.dart';

/// The Measure tab while it loads, in the loaded layout: the top row (the
/// controls drawn disabled), a body-shaped block where the body stands, the
/// view row's block and the sheet at its peek stop (or, on an iPad, the pane
/// with its rows) as bones.
class MeasureSkeleton extends StatelessWidget {
  const MeasureSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final window = context.windowClass;
    const topBar = MeasureTopBar(
      onShare: null,
      onMore: null,
      tab: TryOnTab.photo,
    );
    if (window.isCompact) {
      return LayoutBuilder(
        builder: (context, box) {
          final g = MeasurePhoneGeometry(context, box.maxHeight);
          final stageHeight = g.stageHeight(SheetStop.peek);
          return Stack(
            children: <Widget>[
              Positioned(
                top: g.top,
                left: AppSpaceTokens.s16,
                right: AppSpaceTokens.s16,
                height: MeasurePhoneGeometry.bar,
                child: topBar,
              ),
              Positioned(
                top: g.stageTop,
                left: 0,
                right: 0,
                height: stageHeight,
                child: const _FigureBone(),
              ),
              Positioned(
                top: g.stageTop + stageHeight,
                left: 0,
                right: 0,
                height: MeasurePhoneGeometry.viewRow,
                child: const _ViewBone(),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: g.peekHeight,
                child: const _SheetBone(),
              ),
            ],
          );
        },
      );
    }
    final margin = YouMetrics.margin(context);
    final top = MediaQuery.paddingOf(context).top + 16;
    const pane = _PaneBone();
    final body = Column(
      children: <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: topBar,
        ),
        const Expanded(child: _FigureBone()),
        const SizedBox(
          height: MeasurePhoneGeometry.viewRow,
          child: _ViewBone(),
        ),
      ],
    );
    if (window.isExpanded) {
      return Padding(
        padding: EdgeInsets.only(top: top, bottom: 12, right: margin),
        child: Row(
          children: <Widget>[
            SizedBox(width: 430, child: body),
            const SizedBox(width: AppSpaceTokens.s16),
            const Expanded(child: pane),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: EdgeInsets.fromLTRB(
          margin - AppSpaceTokens.s8,
          top,
          AppSpaceTokens.s16,
          12,
        ),
        child: Column(
          children: <Widget>[
            Expanded(child: body),
            const SizedBox(height: 18),
            SizedBox(
              height: (box.maxHeight * 0.4).clamp(360.0, 520.0),
              child: pane,
            ),
          ],
        ),
      ),
    );
  }
}

class _FigureBone extends StatelessWidget {
  const _FigureBone();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: kMeasureFigureInset),
    child: BodyFigureSkeleton(standing: true),
  );
}

class _ViewBone extends StatelessWidget {
  const _ViewBone();

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: Center(child: Skeleton.block(width: 240, height: 44, round: true)),
  );
}

class _SheetBone extends StatelessWidget {
  const _SheetBone();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.appRadii.xxxl),
        ),
        border: Border(
          top: BorderSide(color: colors.lineHairline),
          left: BorderSide(color: colors.lineHairline),
          right: BorderSide(color: colors.lineHairline),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.lineStrong,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const SizedBox(width: 36, height: 5),
                ),
              ),
              const SizedBox(height: 14),
              const Skeleton.block(width: 170, height: 20),
              const SizedBox(height: 8),
              const Skeleton.block(width: 120, height: 14),
              const SizedBox(height: 22),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Skeleton.block(width: 90, height: 36),
                  Skeleton.block(width: 90, height: 36),
                  Skeleton.block(width: 90, height: 36),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaneBone extends StatelessWidget {
  const _PaneBone();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.xxxl);
    final wide = context.windowClass.isExpanded;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: radius,
        border: Border.all(color: colors.lineHairline),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Skeleton.block(width: 170, height: 20),
                const SizedBox(height: 8),
                const Skeleton.block(width: 120, height: 14),
                const SizedBox(height: 30),
                const Row(
                  children: <Widget>[
                    Skeleton.block(width: 53, height: 36, round: true),
                    SizedBox(width: 8),
                    Skeleton.block(width: 113, height: 36, round: true),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: wide
                      ? Column(
                          children: <Widget>[
                            for (var i = 0; i < 8; i++)
                              const AppMeasurementRowSkeleton(compact: true),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            for (var c = 0; c < 2; c++) ...<Widget>[
                              if (c == 1) const SizedBox(width: 24),
                              Expanded(
                                child: Column(
                                  children: <Widget>[
                                    for (var i = 0; i < 6; i++)
                                      const AppMeasurementRowSkeleton(
                                        compact: true,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
