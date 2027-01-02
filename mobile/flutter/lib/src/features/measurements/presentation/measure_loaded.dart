import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/stop_sheet.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/body_look_picker.dart';
import 'package:apparule/src/features/body/presentation/measure_portrait_view_model.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/swaves_paste.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measure_body_panel.dart';
import 'package:apparule/src/features/measurements/presentation/measure_geometry.dart';
import 'package:apparule/src/features/measurements/presentation/measure_marks.dart';
import 'package:apparule/src/features/measurements/presentation/measure_rings.dart';
import 'package:apparule/src/features/measurements/presentation/measure_sheet.dart';
import 'package:apparule/src/features/measurements/presentation/measurement_edit_sheet.dart';
import 'package:apparule/src/features/measurements/presentation/vault_actions.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/profile/data/measurement_unit_provider.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_sheet.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart'
    show TryOnPhotoPhase, TryOnTab;
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The surface the 3D body draws on in the Measure tab; tests swap it.
final Provider<BodyViewerSurfaceBuilder> measureBodySurfaceProvider =
    Provider<BodyViewerSurfaceBuilder>((ref) => modelViewerSurface);

/// The Measure tab once someone has measured: the body standing on the page
/// (the cut-out picture or the 3D body) with its Front, Side and Back views,
/// and the measurements in a sheet that rests at three heights (phone) or a
/// pane beside and below the body (iPad). A measurement picked in the list
/// lights its ring on the body, and a ring tapped on the body picks its row.
class MeasureLoaded extends ConsumerStatefulWidget {
  const MeasureLoaded({required this.sessions, super.key});

  /// Newest first.
  final List<MeasurementSession> sessions;

  @override
  ConsumerState<MeasureLoaded> createState() => _MeasureLoadedState();
}

class _MeasureLoadedState extends ConsumerState<MeasureLoaded> {
  final AppStopSheetController _sheet = AppStopSheetController();
  final GlobalKey _detailKey = GlobalKey();
  BodyViewAngle _angle = BodyViewAngle.front;
  int _reset = 0;
  bool _moved = false;
  String? _selected;
  MeasureFilter _filter = MeasureFilter.all;

  MeasurePortraitViewModel get _vm =>
      ref.read(measurePortraitViewModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    _sheet.addListener(_onStop);
  }

  @override
  void dispose() {
    _sheet
      ..removeListener(_onStop)
      ..dispose();
    super.dispose();
  }

  void _onStop() {
    if (mounted) setState(() {});
  }

  /// The photo consent: on its own only while never answered, and from the
  /// Photo view's button whenever the person asks (after Not Now too).
  Future<void> _askConsent() async {
    final allowed = await showTryOnConsentSheet(context, portrait: true);
    if (!mounted) return;
    if (allowed) {
      await _vm.allow();
    } else {
      await _vm.decline();
    }
  }

  /// The portrait asked which body to show: Woman or Man is recorded and the
  /// portrait asked for again; closed unanswered, Try Again asks once more.
  Future<void> _askBody() async {
    final choice = await showPortraitBodyChoiceSheet(context);
    if (!mounted) return;
    if (choice == null) {
      _vm.bodyChoiceDismissed();
    } else {
      await _vm.chooseBody(choice);
    }
  }

  Future<void> _deletePicture() async {
    if (!await showTryOnDeleteSheet(context, portrait: true) || !mounted) {
      return;
    }
    final deleted = await runAction(context, _vm.deletePortrait);
    if (deleted && mounted) {
      showAppToast(
        context,
        context.l10n.tryOnPictureDeleted,
        kind: ToastKind.success,
      );
    }
  }

  void _measureAgain() => unawaited(showCaptureOptionsSheet(context, ref));

  /// Picks [name] on the list and the body; picking the open one closes it.
  void _toggle(String name) {
    setState(() => _selected = _selected == name ? null : name);
    if (_selected != null) _reveal();
  }

  /// A ring or pill tapped on the body picks its row, and the sheet rises
  /// to show it.
  void _pickFromBody(String name) {
    setState(() {
      _selected = name;
      if (_filter == MeasureFilter.needsCheck) _filter = MeasureFilter.all;
    });
    if (_sheet.stop == SheetStop.peek) unawaited(_sheet.goTo(SheetStop.half));
    _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _detailKey.currentContext;
      if (!mounted || target == null) return;
      final box = target.findRenderObject()!;
      final position = Scrollable.of(target).position;
      final offset = RenderAbstractViewport.of(
        box,
      ).getOffsetToReveal(box, 0.15).offset;
      position.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  void _setAngle(BodyViewAngle angle) => setState(() {
    _angle = angle;
    _moved = false;
  });

  void _resetView() => setState(() {
    _angle = BodyViewAngle.front;
    _moved = false;
    _reset++;
  });

  void _edit(MetricEntry metric) => unawaited(
    showMeasurementEditSheet(
      context,
      name: metric.name,
      valueCm: metric.latest.valueCm,
      history: metric.history,
      onSave: (value) => ref
          .read(vaultActionsProvider.notifier)
          .correctMeasurement(
            sessionId: metric.latestSession.id,
            name: metric.name,
            valueCm: value,
          ),
    ),
  );

  void _guide() => unawaited(const CaptureGuideRoute().push<void>(context));

  void _share(List<MetricEntry> metrics, MeasureUnit unit) {
    final latest = <Measurement>[for (final m in metrics) m.latest];
    final template = ref.read(manualTemplateProvider).value;
    unawaited(
      shareMeasurements(
        context,
        ref,
        newest: widget.sessions.first,
        latestValues: latest,
        swavesText: swavesPasteText(
          latest,
          unit: unit,
          l10n: context.l10n,
          template: template,
        ),
        unit: unit,
      ),
    );
  }

  void _more(List<MetricEntry> metrics, MeasureUnit unit, bool canDelete) {
    final l10n = context.l10n;
    final latest = <Measurement>[for (final m in metrics) m.latest];
    final template = ref.read(manualTemplateProvider).value;
    final swaves = swavesPasteText(
      latest,
      unit: unit,
      l10n: l10n,
      template: template,
    );
    unawaited(
      Sheet.show<void>(
        context,
        title: l10n.uiAMore,
        child: Builder(
          builder: (sheetContext) {
            void then(VoidCallback action) {
              Navigator.of(sheetContext).pop();
              action();
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (swaves.isNotEmpty)
                  MenuItem(
                    icon: AppIcons.copy,
                    label: l10n.vaultCopyForSwaves,
                    onPressed: () => then(
                      () => unawaited(copyForSwaves(context, swaves)),
                    ),
                  ),
                MenuItem(
                  key: const Key('measure-more-look'),
                  icon: AppIcons.user,
                  label: l10n.bodyLookRowTitle,
                  onPressed: () =>
                      then(() => unawaited(showBodyLookSheet(context))),
                ),
                MenuItem(
                  icon: AppIcons.clock,
                  label: l10n.vaultHistory,
                  onPressed: () =>
                      then(() => unawaited(showSessionsSheet(context))),
                ),
                if (canDelete)
                  MenuItem(
                    icon: AppIcons.trash,
                    label: l10n.tryOnDeletePicture,
                    kind: MenuItemKind.destructive,
                    onPressed: () => then(() => unawaited(_deletePicture())),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    ref
      ..listen(vaultViewModelProvider, (_, _) {
        _vm.refresh();
        ref
          ..invalidate(body3dProvider)
          ..invalidate(measureRendersProvider);
      })
      ..listen(measurePortraitViewModelProvider, (before, after) {
        if (after.photo == TryOnPhotoPhase.consentNeeded &&
            before?.photo != TryOnPhotoPhase.consentNeeded) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_askConsent());
          });
        }
        if (after.photo == TryOnPhotoPhase.bodyChoiceNeeded &&
            before?.photo != TryOnPhotoPhase.bodyChoiceNeeded) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_askBody());
          });
        }
      });
    final portrait = ref.watch(measurePortraitViewModelProvider);
    final renders = ref.watch(measureRendersProvider).value ?? BodyRenders.none;
    final unit = ref.watch(measurementUnitProvider);
    final now = ref.watch(clockProvider)();
    final metrics = metricsOf(widget.sessions);
    final days = now.difference(widget.sessions.first.createdAt).inDays;
    final checkCount = metrics.where(metricNeedsCheck).length;
    if (_filter == MeasureFilter.needsCheck && checkCount == 0) {
      _filter = MeasureFilter.all;
    }
    final shown = _filter == MeasureFilter.all
        ? metrics
        : <MetricEntry>[...metrics.where(metricNeedsCheck)];

    final photo = portrait.shownTab == TryOnTab.photo;
    final angle = photo && !_photoHas(renders, _angle)
        ? BodyViewAngle.front
        : _angle;
    final rings = <RingEntry>[
      for (final m in metrics)
        if (kRingMarks.containsKey(m.name))
          (
            name: m.name,
            label: humanizeMeasureName(m.name, l10n),
            value: formatCm(m.latest.valueCm, unit),
          ),
    ];
    final keys = <({String label, String value})>[];
    for (final names in const <List<String>>[
      <String>['bust', 'chest'],
      <String>['waist'],
      <String>['hip'],
    ]) {
      final metric = metrics.where((m) => names.contains(m.name)).firstOrNull;
      if (metric != null) {
        keys.add((
          label: humanizeMeasureName(metric.name, l10n),
          value: formatCm(metric.latest.valueCm, unit),
        ));
      }
    }

    final stage = MeasureBodyStage(
      portrait: portrait,
      angle: angle,
      resetCount: _reset,
      moved: _moved,
      onMoved: () {
        if (!_moved) setState(() => _moved = true);
      },
      renders: renders,
      rings: rings,
      selected: _selected,
      onSelect: _pickFromBody,
      surfaceBuilder: ref.watch(measureBodySurfaceProvider),
      onTryAgain: _vm.retry,
      onImageFailed: _vm.imageFailed,
      onMeasure: _measureAgain,
      onAllowPhoto: () => unawaited(_askConsent()),
      allPills: !context.windowClass.isCompact,
    );
    final viewRow = MeasureViewRow(
      angle: _moved && !photo ? null : angle,
      onAngle: _setAngle,
      onReset: _resetView,
      enabled: photo ? (a) => _photoHas(renders, a) : null,
    );
    final topBar = MeasureTopBar(
      onShare: () => _share(metrics, unit),
      onMore: () => _more(
        metrics,
        unit,
        portrait.photo == TryOnPhotoPhase.ready && portrait.photoUrl != null,
      ),
      tab: portrait.photoOn && !portrait.checking ? portrait.shownTab : null,
      onTab: _vm.selectTab,
    );

    Widget header(BuildContext context, SheetStop stop) => MeasureHeader(
      title: l10n.vaultHeading,
      subtitle: stop == SheetStop.peek
          ? (days < 1 ? l10n.vaultEyebrowToday : l10n.vaultEyebrowDays(days))
          : l10n.measureSheetSubtitle(metrics.length, days),
      onMeasureAgain: _measureAgain,
      keys: keys,
      peek: stop == SheetStop.peek,
      filter: _filter,
      onFilter: (f) => setState(() => _filter = f),
      allCount: metrics.length,
      checkCount: checkCount,
      unit: unit,
      onUnit: (u) =>
          unawaited(ref.read(measurementUnitProvider.notifier).pick(u)),
    );

    List<Widget> rows({int columns = 1, double side = AppSpaceTokens.s20}) =>
        measureRowSlivers(
          context,
          items: shown,
          unit: unit,
          selected: _selected,
          onSelect: _toggle,
          onEdit: _edit,
          onGuide: _guide,
          detailKey: _detailKey,
          columns: columns,
          side: side,
        );

    final window = context.windowClass;
    if (window.isCompact) {
      return LayoutBuilder(
        builder: (context, box) {
          final g = MeasurePhoneGeometry(context, box.maxHeight);
          final stop = _sheet.stop;
          final stageHeight = g.stageHeight(stop);
          const motion = Duration(milliseconds: 280);
          return Stack(
            children: <Widget>[
              Positioned(
                top: g.top,
                left: AppSpaceTokens.s16,
                right: AppSpaceTokens.s16,
                height: MeasurePhoneGeometry.bar,
                child: topBar,
              ),
              AnimatedPositioned(
                duration: motion,
                curve: Curves.easeOutCubic,
                top: g.stageTop,
                left: 0,
                right: 0,
                height: stageHeight,
                child: stage,
              ),
              AnimatedPositioned(
                duration: motion,
                curve: Curves.easeOutCubic,
                top: g.stageTop + stageHeight,
                left: 0,
                right: 0,
                height: MeasurePhoneGeometry.viewRow,
                child: Center(child: viewRow),
              ),
              Positioned.fill(
                child: AppStopSheet(
                  controller: _sheet,
                  peekHeight: g.peekHeight,
                  halfHeight: g.halfHeight,
                  fullHeight: g.fullHeight,
                  headerHeight: MeasurePhoneGeometry.headerHeight,
                  grabberLabel: l10n.measureSheetGrabber,
                  header: header,
                  slivers: stop == SheetStop.peek ? <Widget>[] : rows(),
                ),
              ),
            ],
          );
        },
      );
    }

    final radius = BorderRadius.circular(context.appRadii.xxxl);
    final pane = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: radius,
        border: Border.all(color: colors.lineHairline),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          children: <Widget>[
            SizedBox(
              height: MeasurePhoneGeometry.headerHeight,
              child: MeasureHeader(
                title: l10n.vaultHeading,
                subtitle: l10n.measureSheetSubtitle(metrics.length, days),
                onMeasureAgain: _measureAgain,
                keys: const <({String label, String value})>[],
                peek: false,
                filter: _filter,
                onFilter: (f) => setState(() => _filter = f),
                allCount: metrics.length,
                checkCount: checkCount,
                unit: unit,
                onUnit: (u) => unawaited(
                  ref.read(measurementUnitProvider.notifier).pick(u),
                ),
                side: 24,
                top: 22,
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: <Widget>[
                  ...rows(
                    columns: window.isExpanded ? 1 : 2,
                    side: 24,
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpaceTokens.s24),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return _WideLayout(
      expanded: window.isExpanded,
      topBar: topBar,
      stage: stage,
      viewRow: viewRow,
      pane: pane,
    );
  }

  bool _photoHas(BodyRenders renders, BodyViewAngle angle) => switch (angle) {
    BodyViewAngle.front => true,
    BodyViewAngle.side => renders.side != null,
    BodyViewAngle.back => renders.back != null,
  };
}

/// The iPad layouts, beside the rail: portrait stacks the body over the
/// two-column pane (the body takes what the pane leaves); landscape sets the
/// body pane (about 430 wide) beside the measurements pane (about 580).
class _WideLayout extends StatelessWidget {
  const _WideLayout({
    required this.expanded,
    required this.topBar,
    required this.stage,
    required this.viewRow,
    required this.pane,
  });

  final bool expanded;
  final Widget topBar;
  final Widget stage;
  final Widget viewRow;
  final Widget pane;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 16;
    final body = Column(
      children: <Widget>[
        topBar,
        Expanded(child: stage),
        viewRow,
      ],
    );
    if (expanded) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          kMeasureWideInsets.left,
          top,
          kMeasureWideInsets.right,
          kMeasureWideInsets.bottom,
        ),
        child: Row(
          children: <Widget>[
            SizedBox(width: 430, child: body),
            const SizedBox(width: AppSpaceTokens.s16),
            Expanded(child: pane),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final paneHeight = (box.maxHeight * 0.4).clamp(360.0, 520.0);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            kMeasureWideInsets.left,
            top,
            kMeasureWideInsets.right,
            kMeasureWideInsets.bottom,
          ),
          child: Column(
            children: <Widget>[
              Expanded(child: body),
              const SizedBox(height: 18),
              SizedBox(height: paneHeight, child: pane),
            ],
          ),
        );
      },
    );
  }
}
