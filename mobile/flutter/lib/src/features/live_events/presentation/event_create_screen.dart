import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart'
    show deviceRegionProvider;
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_time_sheet.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/progress.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/presentation/ads_create_screen.dart'
    show creativeUploadError;
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final FutureProvider<List<FashionWeek>> _weeksProvider =
    FutureProvider.autoDispose<List<FashionWeek>>(
      (ref) => ref.watch(eventRepositoryProvider).fashionWeeks(),
    );

/// Event Create (Figma 419:10445): name, date, time, location and an optional
/// fashion week, then Publish Event or Save Draft; with an event to edit, the
/// same form saves its changes. Organiser and designer accounts and staff
/// only; a form
/// that cannot publish says what to fix and keeps what was typed.
class EventCreateScreen extends ConsumerStatefulWidget {
  const EventCreateScreen({this.editId, super.key});

  /// The event this form edits; null creates a new one.
  final String? editId;

  @override
  ConsumerState<EventCreateScreen> createState() => _EventCreateScreenState();
}

class _EventCreateScreenState extends ConsumerState<EventCreateScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _where = TextEditingController();
  DateTime? _day;
  TimeOfDay _time = const TimeOfDay(hour: 19, minute: 0);
  FashionWeek? _week;
  bool _tried = false;
  bool _seeded = false;
  bool _saving = false;
  bool _denied = false;
  String? _serverError;

  /// The iPad cover (Figma iPad New Event, Add Cover Photo): the picked
  /// photo, its media id once uploaded, the upload's progress while it
  /// goes, and why it did not.
  String? _coverPath;
  String? _coverId;
  double? _coverProgress;
  String? _coverError;

  @override
  void dispose() {
    _name.dispose();
    _where.dispose();
    super.dispose();
  }

  bool get _editing => widget.editId != null;

  /// Fills the form once from the event being edited.
  void _seed(Event event, List<FashionWeek> weeks) {
    _seeded = true;
    _name.text = event.title;
    _where.text = event.online || event.venue.isEmpty
        ? ''
        : '${event.venue}, ${event.city}';
    _day = DateTime(
      event.startsAt.year,
      event.startsAt.month,
      event.startsAt.day,
    );
    _time = TimeOfDay(hour: event.startsAt.hour, minute: event.startsAt.minute);
    _week = weeks.where((w) => w.id == event.fashionWeekId).firstOrNull;
    _coverPath = event.coverAsset.isEmpty ? null : event.coverAsset;
    _editedEvent = event;
  }

  Event? _editedEvent;

  DateTime _startsAt(DateTime now) {
    final day = _day ?? DateTime(now.year, now.month, now.day);
    return DateTime(day.year, day.month, day.day, _time.hour, _time.minute);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final access = ref.watch(hostAccessProvider);
    final denied = _denied || (access != null && !access.events);
    if (denied && LiveLayout.wide(context)) {
      return LiveGatePage(
        title: l10n.eventCreateTitle,
        media: const LiveAssetPhoto(LivePictures.designers),
        heading: l10n.eventCreateNoAccessTitle,
        body: l10n.eventCreateNoAccessBody,
        actionLabel: l10n.eventCreateNoAccessAction,
        onAction: () => unawaited(const EventsRoute().push<void>(context)),
      );
    }
    if (denied) {
      return LivePage(
        title: l10n.eventCreateTitle,
        body: LiveStateView.noAccess(
          title: l10n.eventCreateNoAccessTitle,
          body: l10n.eventCreateNoAccessBody,
          actionLabel: l10n.eventCreateNoAccessAction,
          onAction: () => unawaited(const EventsRoute().push<void>(context)),
        ),
      );
    }
    final now = ref.watch(clockProvider)();
    // D72: a host under 18 sets no venue, so their event is online.
    final online = !(access?.venue ?? true);
    final editing = _editing
        ? ref.watch(eventDetailProvider(widget.editId!))
        : null;
    if (editing != null && !_seeded) {
      final loaded = editing.value;
      if (loaded == null) {
        return LivePage(
          title: l10n.organiserEditTitle,
          body: editing.hasError
              ? LiveLoadFailed(
                  title: l10n.eventErrorTitle,
                  onRetry: () =>
                      ref.invalidate(eventDetailProvider(widget.editId!)),
                )
              : const _CreateSkeleton(),
        );
      }
      _seed(loaded, ref.watch(_weeksProvider).value ?? const <FashionWeek>[]);
    }
    final title = _editing ? l10n.organiserEditTitle : l10n.eventCreateTitle;
    final nameMissing = _name.text.trim().isEmpty;
    final past = !_startsAt(now).isAfter(now);
    final placeMissing = !online && _place == null;
    final problems = <bool>[
      nameMissing,
      past,
      placeMissing,
    ].where((p) => p).length;
    final showErrors = _tried && problems > 0;
    final mainLabel = _editing
        ? l10n.organiserSaveChanges
        : l10n.eventCreatePublish;
    if (_saving && LiveLayout.wide(context)) {
      return _wide(
        context,
        notice: null,
        fields: const <Widget>[_CreateSkeleton(scrolls: false)],
        action: Button(
          label: mainLabel,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: null,
        ),
      );
    }
    if (_saving) {
      return LivePage(
        title: title,
        body: const _CreateSkeleton(),
        actions: <Widget>[
          Button(
            label: mainLabel,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: null,
          ),
        ],
      );
    }
    final weeks = ref.watch(_weeksProvider).value ?? const <FashionWeek>[];
    final name = AppTextField(
      label: l10n.eventCreateName,
      hintText: l10n.fieldHintEventName,
      controller: _name,
      textCapitalization: TextCapitalization.words,
      maxLength: 120,
      errorText: _tried && nameMissing ? l10n.eventCreateNameMissing : null,
      onChanged: (_) => setState(() {}),
    );
    final when = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Expanded(
          child: Builder(
            builder: (field) => AppSelectField(
              label: l10n.eventCreateDate,
              value: liveDayYear(_day ?? now),
              onPressed: () => unawaited(_pickDay(field, now)),
            ),
          ),
        ),
        Expanded(
          child: Builder(
            builder: (field) => AppSelectField(
              label: l10n.eventCreateTime,
              value: AppTimeSheet.formatTime(_time),
              onPressed: () => unawaited(_pickTime(field)),
            ),
          ),
        ),
      ],
    );
    final where = online
        ? AppBannerRow(
            icon: AppIcons.globe,
            title: l10n.eventOnline,
            message: l10n.eventCreateOnlineOnly,
          )
        : AppTextField(
            label: l10n.eventCreateLocation,
            controller: _where,
            hintText: l10n.eventCreateLocationHint,
            textCapitalization: TextCapitalization.words,
            errorText: _tried && placeMissing
                ? l10n.eventCreateLocationMissing
                : null,
            onChanged: (_) => setState(() {}),
          );
    final week = AppSelectField(
      label: l10n.eventCreateWeek,
      value: _week?.name,
      hintText: l10n.eventCreateWeekHint,
      onPressed: weeks.isEmpty ? null : () => unawaited(_pickWeek(weeks)),
    );
    final fields = <Widget>[
      name,
      const SizedBox(height: AppSpaceTokens.s12),
      when,
      const SizedBox(height: AppSpaceTokens.s12),
      where,
      const SizedBox(height: AppSpaceTokens.s12),
      week,
    ];
    final publish = Button(
      label: mainLabel,
      expand: true,
      // A cover on its way up is waited for.
      onPressed: _coverProgress != null
          ? null
          : () => unawaited(_publish(now, publish: !_editing)),
    );
    final saveDraft = _editing
        ? null
        : Button(
            label: l10n.organiserSaveDraft,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: _coverProgress != null
                ? null
                : () => unawaited(_publish(now, publish: false)),
          );
    if (LiveLayout.wide(context)) {
      final problem = showErrors || _serverError != null;
      return _wide(
        context,
        coverError: _coverError,
        notice: problem
            ? AppBannerRow(
                tone: BannerTone.error,
                icon: AppIcons.alertCircle,
                title: _serverError != null
                    ? l10n.goLiveSetupErrorTitle
                    : l10n.eventCreateFixTitle(problems),
                message:
                    _serverError ??
                    (nameMissing && past
                        ? l10n.eventCreateFixBody
                        : nameMissing
                        ? l10n.eventCreateNameMissing
                        : past
                        ? l10n.eventCreateFixTime
                        : l10n.eventCreateLocationMissing),
              )
            : null,
        fields: fields,
        action: saveDraft == null
            ? publish
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[publish, saveDraft],
              ),
      );
    }
    return LivePage(
      title: title,
      body: Builder(
        builder: (context) => ListView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              0,
              AppSpaceTokens.s16,
              AppSpaceTokens.s24,
            ),
          ),
          children: <Widget>[
            if (showErrors || _serverError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
                child: AppBannerRow(
                  tone: BannerTone.error,
                  icon: AppIcons.alertCircle,
                  title: _serverError != null
                      ? l10n.goLiveSetupErrorTitle
                      : l10n.eventCreateFixTitle(problems),
                  message:
                      _serverError ??
                      (nameMissing && past
                          ? l10n.eventCreateFixBody
                          : nameMissing
                          ? l10n.eventCreateNameMissing
                          : past
                          ? l10n.eventCreateFixTime
                          : l10n.eventCreateLocationMissing),
                ),
              ),
            ...fields,
          ],
        ),
      ),
      actions: <Widget>[publish, ?saveDraft],
    );
  }

  /// New Event across the iPad window (Figma iPad New Event): the cover
  /// card beside the form in landscape and across the page above it in
  /// portrait, the fields one under another as on the phone, at the
  /// form's readable width.
  Widget _wide(
    BuildContext context, {
    required Widget? notice,
    required List<Widget> fields,
    required Widget action,
    String? coverError,
  }) {
    final banners = <Widget>[
      if (coverError != null)
        AppBannerRow(
          tone: BannerTone.error,
          icon: AppIcons.alertCircle,
          title: context.l10n.eventCreateCover,
          message: coverError,
        ),
      ?notice,
    ];
    return LiveCardFormPage(
      title: _editing
          ? context.l10n.organiserEditTitle
          : context.l10n.eventCreateTitle,
      cardAspect: null,
      card: _cover(context),
      form: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final banner in banners) ...<Widget>[
            banner,
            const SizedBox(height: AppSpaceTokens.s12),
          ],
          ...fields,
        ],
      ),
      action: action,
    );
  }

  /// The cover card: Add Cover Photo until a photo is picked, then the
  /// photo shown whole; a tap picks another. A line along its foot shows
  /// the upload going.
  Widget _cover(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final path = _coverPath;
    final progress = _coverProgress;
    return AppTapArea(
      onPressed: progress != null || _saving
          ? null
          : () => unawaited(_pickCover()),
      radius: BorderRadius.circular(LiveCardFormPage.radius),
      semanticLabel: l10n.eventCreateCover,
      builder: (context, state) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (path != null)
            FocusPhoto(image: seedMediaImage(path))
          else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Icon(
                    AppIcons.image,
                    size: AppIconTokens.xl,
                    color: colors.textSecondary,
                  ),
                  Text(
                    l10n.eventCreateCover,
                    style: context.appType.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          if (progress != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AppProgressBar(
                value: progress,
                height: 3,
                trackColor: Colors.transparent,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickCover() async {
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isEmpty || !mounted) return;
    final path = picked.first.url;
    setState(() {
      _coverPath = path;
      _coverId = null;
      _coverProgress = 0;
      _coverError = null;
    });
    try {
      final id = await ref
          .read(eventRepositoryProvider)
          .uploadCover(
            path,
            onProgress: (f) {
              if (mounted) setState(() => _coverProgress = f);
            },
          );
      if (!mounted) return;
      setState(() {
        _coverId = id;
        _coverProgress = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _coverPath = null;
        _coverProgress = null;
        _coverError = creativeUploadError(error, l10n: context.l10n);
      });
    }
  }

  Future<void> _pickDay(BuildContext anchor, DateTime now) async {
    final l10n = context.l10n;
    final picked = await showAppDateSheet(
      context,
      anchor: anchor,
      title: l10n.eventCreateDate,
      confirmLabel: l10n.dateSheetConfirm,
      previousMonthLabel: l10n.dateSheetPreviousMonth,
      nextMonthLabel: l10n.dateSheetNextMonth,
      initial: _day ?? now,
      first: DateTime(now.year, now.month, now.day),
      last: now.add(const Duration(days: 365)),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  Future<void> _pickTime(BuildContext anchor) async {
    final l10n = context.l10n;
    final picked = await Sheet.showAnchored<TimeOfDay>(
      context,
      anchor: anchor,
      title: l10n.eventCreateTime,
      child: Builder(
        builder: (sheet) => AppTimeSheet(
          initial: _time,
          confirmLabel: l10n.eventCreateTimeConfirm,
          onConfirm: (t) => Navigator.of(sheet).pop(t),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _time = picked);
  }

  Future<void> _pickWeek(List<FashionWeek> weeks) async {
    final l10n = context.l10n;
    final picked = await showAppSelectSheet<String>(
      context,
      title: l10n.eventCreateWeek,
      selected: _week?.id ?? '',
      options: <AppSelectOption<String>>[
        AppSelectOption<String>(value: '', label: l10n.eventCreateWeekNone),
        for (final w in weeks)
          AppSelectOption<String>(value: w.id, label: w.name),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _week = weeks.where((w) => w.id == picked).firstOrNull);
  }

  /// The typed `Venue, City`, split at its last comma; null until both
  /// parts are there.
  ({String venue, String city})? get _place {
    final where = _where.text.trim();
    final cut = where.lastIndexOf(',');
    if (cut < 0) return null;
    final venue = where.substring(0, cut).trim();
    final city = where.substring(cut + 1).trim();
    if (venue.isEmpty || city.isEmpty) return null;
    return (venue: venue, city: city);
  }

  Future<void> _publish(DateTime now, {required bool publish}) async {
    final name = _name.text.trim();
    final startsAt = _startsAt(now);
    final viewer = ref.read(signedInViewerProvider).value;
    final access = ref.read(hostAccessProvider);
    final online = !(access?.venue ?? true);
    final place = _place;
    setState(() {
      _tried = true;
      _serverError = null;
    });
    if (name.isEmpty || !startsAt.isAfter(now)) return;
    if (!online && place == null) return;
    // The venue's country is the account's own, else the device's region.
    final country = viewer?.country.isNotEmpty ?? false
        ? viewer!.country
        : ref.read(deviceRegionProvider) ?? '';
    setState(() => _saving = true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      final Event event;
      if (_editing) {
        event = await repo.update(
          widget.editId!,
          title: name,
          startsAt: startsAt,
          venue: place?.venue ?? '',
          city: place?.city ?? '',
          country: online ? '' : country,
          online: online,
          fashionWeekId: _week?.id,
          coverMediaId: _coverId,
          description: _editedEvent?.description ?? '',
          timezone: _editedEvent?.timezone ?? eventDefaultTimezone,
        );
      } else {
        event = await repo.create(
          title: name,
          startsAt: startsAt,
          venue: place?.venue ?? '',
          city: place?.city ?? '',
          country: online ? '' : country,
          online: online,
          fashionWeekId: _week?.id,
          coverMediaId: _coverId,
          publish: publish,
        );
      }
      ref
        ..invalidate(eventsListProvider)
        ..invalidate(myEventsProvider)
        ..invalidate(eventDetailProvider(event.id));
      if (!mounted) return;
      if (_editing) {
        leaveScreen(context);
      } else {
        EventRoute(id: event.id).pushReplacement(context);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _denied = isNoAccess(error);
        _serverError = _denied ? null : context.l10n.eventCreateFixTime;
      });
      if (!_denied && !_isPast(error)) {
        setState(() => _serverError = context.l10n.actionFailedToast);
      }
    }
  }

  bool _isPast(Object error) => apiErrorCode(error) == 'event_in_past';
}

class _CreateSkeleton extends StatelessWidget {
  const _CreateSkeleton({this.scrolls = true});

  /// False inside the iPad form, which scrolls the body itself and draws
  /// the cover in its own card: the four fields alone.
  final bool scrolls;

  @override
  Widget build(BuildContext context) {
    if (!scrolls) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[_FieldBar(), _FieldBar(), _FieldBar(), _FieldBar()],
      );
    }
    final children = <Widget>[
      LayoutBuilder(
        builder: (context, box) =>
            LiveBar(width: box.maxWidth, height: 140, radius: 16),
      ),
      for (var i = 0; i < 4; i++) ...<Widget>[
        const SizedBox(height: AppSpaceTokens.s12),
        const LiveBar(width: 80, height: 10),
        const SizedBox(height: AppSpaceTokens.s8),
        LayoutBuilder(
          builder: (context, box) => LiveBar(width: box.maxWidth, height: 44),
        ),
      ],
    ];
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: children,
    );
  }
}

/// One loading field of the iPad form: its label and its line.
class _FieldBar extends StatelessWidget {
  const _FieldBar();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpaceTokens.s8,
    children: <Widget>[
      const LiveBar(width: 80, height: 10),
      LayoutBuilder(
        builder: (context, box) => LiveBar(width: box.maxWidth, height: 44),
      ),
    ],
  );
}
