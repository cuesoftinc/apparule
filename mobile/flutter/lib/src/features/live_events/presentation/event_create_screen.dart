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
import 'package:apparule/src/core/ui/app_switch.dart';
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
import 'package:apparule/src/core/utils/device_timezone.dart';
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
import 'package:apparule/src/features/orders/presentation/country_field.dart';
import 'package:apparule/src/features/orders/presentation/order_action_sheets.dart'
    show showOrderConfirmSheet;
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

  /// The venue's country as an ISO code, held for [CountryField].
  final TextEditingController _country = TextEditingController();
  bool _guestList = false;
  bool _countryTouched = false;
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
    _country.dispose();
    super.dispose();
  }

  /// The device's time zone, read once so a publish never waits on it.
  String _zone = 'UTC';

  @override
  void initState() {
    super.initState();
    if (!_editing) {
      _country.text = defaultEventCountry(
        account: ref.read(signedInViewerProvider).value?.country,
        region: ref.read(deviceRegionProvider),
      );
    }
    unawaited(
      deviceTimezone().then((zone) {
        if (mounted) _zone = zone;
      }),
    );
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
    _country.text = event.country;
    _guestList = event.guestListVisible;
    _editedEvent = event;
  }

  Event? _editedEvent;

  /// The day shown and used until one is picked: today, or tomorrow when
  /// the default time has already passed today.
  DateTime _dayOrDefault(DateTime now) {
    final picked = _day;
    if (picked != null) return picked;
    final today = DateTime(now.year, now.month, now.day);
    final todayAt = DateTime(
      today.year,
      today.month,
      today.day,
      _time.hour,
      _time.minute,
    );
    return todayAt.isAfter(now) ? today : today.add(const Duration(days: 1));
  }

  DateTime _startsAt(DateTime now) {
    final day = _dayOrDefault(now);
    return DateTime(day.year, day.month, day.day, _time.hour, _time.minute);
  }

  /// True once anything was typed or picked, so Back asks before it drops it.
  bool get _dirty =>
      !_editing &&
      !_saving &&
      (_name.text.trim().isNotEmpty ||
          _where.text.trim().isNotEmpty ||
          _guestList ||
          _day != null ||
          _week != null ||
          _coverPath != null);

  Future<void> _confirmLeave() async {
    final l10n = context.l10n;
    final sure = await showOrderConfirmSheet(
      context,
      title: l10n.eventCreateDiscardTitle,
      body: l10n.eventCreateDiscardBody,
      confirmLabel: l10n.summaryDiscard,
      destructive: true,
    );
    if (sure == true && mounted) leaveScreen(context);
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
    // The account's country arrives after the form opens: it fills the
    // field until the host picks one.
    ref.listen(signedInViewerProvider, (_, viewer) {
      if (_editing || _countryTouched || _country.text.isNotEmpty) return;
      _country.text = defaultEventCountry(
        account: viewer.value?.country,
        region: ref.read(deviceRegionProvider),
      );
    });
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
    final countryMissing = !online && _country.text.trim().isEmpty;
    final problems = <bool>[
      nameMissing,
      past,
      placeMissing,
      countryMissing,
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
          flex: 3,
          child: Builder(
            builder: (field) => AppSelectField(
              label: l10n.eventCreateDate,
              value: _dayLabel(_dayOrDefault(now), now),
              onPressed: () => unawaited(_pickDay(field, now)),
            ),
          ),
        ),
        Expanded(
          flex: 2,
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
    final country = online
        ? null
        : CountryField(
            controller: _country,
            label: l10n.eventCreateCountry,
            errorText: _tried && countryMissing
                ? l10n.eventCreateCountryMissing
                : null,
            onChanged: () => setState(() => _countryTouched = true),
          );
    final guestList = _SwitchRow(
      title: l10n.eventCreateGuestList,
      helper: l10n.eventCreateGuestListHelper,
      value: _guestList,
      onChanged: (v) => setState(() => _guestList = v),
    );
    final week = AppSelectField(
      label: l10n.eventCreateWeek,
      value: _week?.name,
      hintText: l10n.eventCreateWeekHint,
      onPressed: weeks.isEmpty ? null : () => unawaited(_pickWeek(weeks)),
    );
    final fields = <Widget>[
      if (!LiveLayout.wide(context)) ...<Widget>[
        SizedBox(height: 140, child: _cover(context)),
        const SizedBox(height: AppSpaceTokens.s12),
      ],
      name,
      const SizedBox(height: AppSpaceTokens.s12),
      when,
      const SizedBox(height: AppSpaceTokens.s12),
      where,
      const SizedBox(height: AppSpaceTokens.s12),
      if (country != null) ...<Widget>[
        country,
        const SizedBox(height: AppSpaceTokens.s12),
      ],
      week,
      const SizedBox(height: AppSpaceTokens.s16),
      guestList,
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
                        : placeMissing
                        ? l10n.eventCreateLocationMissing
                        : l10n.eventCreateCountryMissing),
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
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: LivePage(
        title: title,
        onBack: _dirty ? () => unawaited(_confirmLeave()) : null,
        body: Builder(
          builder: (context) => ListView(
            padding: appScrollPadding(
              context,
              const EdgeInsets.only(bottom: AppSpaceTokens.s24),
            ),
            children: <Widget>[
              if (showErrors || _serverError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    0,
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s12,
                  ),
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
                            : placeMissing
                            ? l10n.eventCreateLocationMissing
                            : l10n.eventCreateCountryMissing),
                  ),
                ),
              // The buttons that end the list sit 20 from the sides, so the
              // fields do too.
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s20,
                  ),
                  child: field,
                ),
              const AppScreenTail(),
            ],
          ),
        ),
        actions: <Widget>[publish, ?saveDraft],
      ),
    );
  }

  /// `Sun 13 Dec`, with the year only when it is not this one, so the Date
  /// field never clips beside Time.
  String _dayLabel(DateTime day, DateTime now) =>
      day.year == now.year ? liveDay(day) : liveDayYear(day);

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
      initial: _dayOrDefault(now),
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
    final access = ref.read(hostAccessProvider);
    final online = !(access?.venue ?? true);
    final place = _place;
    setState(() {
      _tried = true;
      _serverError = null;
    });
    if (name.isEmpty || !startsAt.isAfter(now)) return;
    final country = _country.text.trim();
    if (!online && (place == null || country.isEmpty)) return;
    setState(() => _saving = true);
    final zone = _zone;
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
          guestListVisible: _guestList,
          online: online,
          fashionWeekId: _week?.id,
          coverMediaId: _coverId,
          description: _editedEvent?.description ?? '',
          timezone: zone,
        );
      } else {
        event = await repo.create(
          title: name,
          startsAt: startsAt,
          venue: place?.venue ?? '',
          city: place?.city ?? '',
          country: online ? '' : country,
          guestListVisible: _guestList,
          online: online,
          fashionWeekId: _week?.id,
          coverMediaId: _coverId,
          timezone: zone,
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

/// The country a new event starts with: the account's own, else the
/// device's region, else none.
String defaultEventCountry({String? account, String? region}) {
  if (account != null && account.isNotEmpty) return account.toUpperCase();
  if (region != null && region.isNotEmpty) return region.toUpperCase();
  return '';
}

/// A label, its helper line and a switch, as one tappable row.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.helper,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String helper;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: () => onChanged(!value),
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: title,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s4,
                children: <Widget>[
                  Text(
                    title,
                    style: type.label.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    helper,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            ExcludeSemantics(
              child: IgnorePointer(
                child: AppSwitch(value: value, onChanged: onChanged),
              ),
            ),
          ],
        ),
      ),
    );
  }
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
