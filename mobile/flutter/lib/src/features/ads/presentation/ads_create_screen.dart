import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_time_sheet.dart';
import 'package:apparule/src/core/ui/audience_selector.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/currency_picker.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/upload_slot.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The own posts a campaign can promote.
final FutureProvider<List<Post>> adsOwnPostsProvider =
    FutureProvider.autoDispose<List<Post>>((ref) async {
      final viewer = await ref.watch(signedInViewerProvider.future);
      if (!viewer.canAdvertise) return const <Post>[];
      return ref.watch(postRepositoryProvider).postsBy(viewer.username);
    });

/// A caption as a headline: at most 40 characters, cut at a word.
String _headlineOf(String caption) {
  final text = caption.trim();
  if (text.length <= 40) return text;
  final cut = text.substring(0, 40);
  final space = cut.lastIndexOf(' ');
  return (space > 20 ? cut.substring(0, space) : cut).trimRight();
}

/// The amount as the field shows it: grouped, with no symbol.
String _fieldAmount(int minor, String currency) => formatMoney(
  minor,
  currency: currency,
).replaceFirst(currencySymbol(currency), '').trim();

const List<String> _interests = <String>[
  'Ankara',
  'Aso Oke',
  'Bridal',
  'Menswear',
  'Lace',
  'Streetwear',
];

const List<(String, String)> _ctas = <(String, String)>[
  ('view_look', 'Shop the Look'),
  ('request_look', 'Request This Look'),
  ('view_profile', 'View Profile'),
];

/// New Campaign: four steps in one screen. Creative (a post of yours, or a
/// photo for a story ad, a headline and a button), Audience (everyone,
/// followers or interests, and where), Budget and Dates (currency, budget,
/// dates, time and the estimate with VAT on top, C67), and Review and Pay.
/// The engine charges after review (D76), so the last step submits the ad
/// for review and Campaign Payment takes the money once it is approved.
/// States: Loading, Empty (no posts), Error and No Access on every step.
class AdsCreateScreen extends ConsumerStatefulWidget {
  const AdsCreateScreen({this.editId, super.key});

  /// Set by Edit Ad: the rejected campaign this form edits and sends again.
  final String? editId;

  @override
  ConsumerState<AdsCreateScreen> createState() => _AdsCreateScreenState();
}

class _AdsCreateScreenState extends ConsumerState<AdsCreateScreen> {
  bool _pickingCountry = false;
  static const int _steps = 4;
  static const String _stepLabels =
      'Creative|Audience|Budget and Dates|Review and Pay';

  int _step = 0;
  bool _story = false;
  String? _postId;
  Post? _post;
  Campaign? _editing;
  bool _loadingEdit = false;
  bool _editFailed = false;
  String? _mediaId;
  String? _mediaPath;
  double? _uploadProgress;

  /// The safety check is starting after a quiet spell; the photo goes again.
  bool _safetyStarting = false;
  final TextEditingController _headline = TextEditingController();
  String _cta = 'view_look';
  late AudienceDraft _audience = AudienceDraft(
    kind: AdAudience.interests,
    styleTags: const <String>['Ankara'],
    country: _ownCountry(ref.read(accountCountryProvider)),
  );

  /// Set once the advertiser picks a Location; the account's country then
  /// no longer moves it.
  bool _countryPicked = false;

  /// The account's own country, else the phone's region; null (everywhere)
  /// when neither is known.
  String? _ownCountry(String? account) =>
      account ?? ref.read(deviceRegionProvider)?.toUpperCase();

  /// The rate card's currency; empty until the card arrives (the API answers
  /// the advertiser's own currency when ads are priced in it).
  String _currency = '';
  final TextEditingController _budget = TextEditingController();
  int? _budgetMinor;
  late DateTime _start = _defaultStart();
  late DateTime _end = _start.add(const Duration(days: 7));
  Estimate? _estimate;
  bool _estimating = false;
  Timer? _debounce;
  AudienceSize? _audienceSize;
  bool _sizeFailed = false;
  Timer? _sizeDebounce;
  bool _sending = false;
  String? _error;
  RateCard? _card;

  static DateTime _defaultStart() {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 9);
  }

  @override
  void initState() {
    super.initState();
    _headline.addListener(() => setState(() {}));
    if (widget.editId == null) {
      // The account's own country once it loads, until a Location is picked.
      ref.listenManual<String?>(accountCountryProvider, (_, account) {
        final country = _ownCountry(account);
        if (_countryPicked || _audience.country == country) return;
        setState(() => _audience = _audience.copyWith(country: country));
        _scheduleAudienceSize();
      });
      unawaited(_loadCard(null));
      _scheduleAudienceSize();
    } else {
      _loadingEdit = true;
      unawaited(_loadEdit(widget.editId!));
    }
  }

  /// Puts the rejected campaign back in the form.
  Future<void> _loadEdit(String id) async {
    try {
      final c = await ref.read(adsRepositoryProvider).campaign(id);
      if (!mounted) return;
      final soonest = DateTime.now().add(const Duration(hours: 2));
      setState(() {
        _editing = c;
        _story = c.postId == null;
        _postId = c.postId;
        _mediaId = c.mediaId;
        _mediaPath = c.mediaUrl;
        _headline.text = c.creative.headline ?? c.name;
        _cta = c.ctaKey ?? _cta;
        _audience = c.audience ?? _audience;
        _currency = c.currency;
        _budgetMinor = c.budgetMinor;
        _budget.text = _fieldAmount(c.budgetMinor, c.currency);
        final start = c.startsAt?.toLocal();
        final end = c.endsAt?.toLocal();
        if (start != null && end != null && start.isAfter(soonest)) {
          _start = start;
          _end = end;
        }
        _loadingEdit = false;
      });
      unawaited(_loadCard(c.currency));
      _scheduleAudienceSize();
      _scheduleEstimate();
    } on Object {
      if (mounted) {
        setState(() {
          _loadingEdit = false;
          _editFailed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _sizeDebounce?.cancel();
    _headline.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _loadCard(String? currency) async {
    try {
      final card = await ref
          .read(adsRepositoryProvider)
          .rateCard(currency: currency, region: ref.read(deviceRegionProvider));
      if (!mounted) return;
      setState(() {
        _card = card;
        _currency = card.currency;
        // No currency of the advertiser's own: they choose one first.
        if (card.currency.isEmpty) return;
        if (_budgetMinor == null) {
          _budgetMinor = card.minimumMinor;
          _budget.text = _fieldAmount(card.minimumMinor, card.currency);
        }
      });
      if (card.currency.isNotEmpty) _scheduleEstimate();
    } on Object {
      // The Budget step reports a missing rate card.
    }
  }

  String get _stepTitle => _stepLabels.split('|')[_step];

  /// The audience country's name, its code until the names arrive, or
  /// Everywhere when the ad names no country.
  String _countryName(String? code) {
    if (code == null) return 'Everywhere';
    return countryByCode(ref.watch(countriesProvider).value, code)?.name ??
        code;
  }

  int get _days => _end.difference(_start).inDays.clamp(1, 30);

  List<AdPlacement> get _placements => _story
      ? const <AdPlacement>[AdPlacement.story]
      : const <AdPlacement>[AdPlacement.feed];

  bool get _creativeReady {
    final headline = _headline.text.trim();
    if (headline.isEmpty || headline.length > 40) return false;
    return _story ? _mediaId != null : _postId != null;
  }

  bool get _budgetReady {
    final minor = _budgetMinor;
    final card = _card;
    return minor != null &&
        card != null &&
        card.currency.isNotEmpty &&
        minor >= card.minimumMinor;
  }

  void _scheduleAudienceSize() {
    _sizeDebounce?.cancel();
    final asked = _audience;
    setState(() {
      _audienceSize = null;
      _sizeFailed = false;
    });
    _sizeDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final size = await ref.read(adsRepositoryProvider).audienceSize(asked);
        if (!mounted || _audience != asked) return;
        setState(() => _audienceSize = size);
      } on Object {
        if (mounted && _audience == asked) {
          setState(() => _sizeFailed = true);
        }
      }
    });
  }

  void _scheduleEstimate() {
    _debounce?.cancel();
    final minor = _budgetMinor;
    if (minor == null || minor <= 0 || _currency.isEmpty) {
      setState(() => _estimate = null);
      return;
    }
    setState(() => _estimating = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final e = await ref
            .read(adsRepositoryProvider)
            .estimate(
              budgetMinor: minor,
              currency: _currency,
              days: _days,
              placements: _placements,
              audience: _audience,
              startsAt: _start,
            );
        if (!mounted || _budgetMinor != minor) return;
        setState(() {
          _estimate = e;
          _estimating = false;
        });
      } on Object {
        if (mounted) setState(() => _estimating = false);
      }
    });
  }

  Future<void> _pickPhoto() async {
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _uploadProgress = 0;
      _safetyStarting = false;
      _mediaPath = picked.first.url;
      _error = null;
    });
    try {
      final id = await ref
          .read(adsRepositoryProvider)
          .uploadCreative(
            picked.first.url,
            onProgress: (f) {
              if (mounted) setState(() => _uploadProgress = f);
            },
            onSafetyCheckStarting: () {
              if (mounted) setState(() => _safetyStarting = true);
            },
          );
      if (!mounted) return;
      setState(() {
        _mediaId = id;
        _uploadProgress = null;
        _safetyStarting = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _mediaPath = null;
        _uploadProgress = null;
        _safetyStarting = false;
        _error = creativeUploadError(error);
      });
    }
  }

  Future<void> _pickCurrency(BuildContext anchor) async {
    final options = adCurrencyChoices(_card);
    if (options.isEmpty) {
      // No rate card yet: ask for it again rather than offer a guess.
      return _loadCard(_currency.isEmpty ? null : _currency);
    }
    final picked = await Sheet.showAnchored<String>(
      context,
      anchor: anchor,
      title: context.l10n.copy025,
      child: Builder(
        builder: (sheet) => CurrencyPicker(
          selected: _currency,
          options: options,
          onChanged: (c) => Navigator.of(sheet).pop(c),
        ),
      ),
    );
    if (picked == null || picked == _currency || !mounted) return;
    setState(() {
      _currency = picked;
      _budgetMinor = null;
      _budget.clear();
      _estimate = null;
    });
    await _loadCard(picked);
  }

  Future<void> _pickDate(BuildContext anchor, {required bool start}) async {
    final now = DateTime.now();
    final picked = await showAppDateSheet(
      context,
      anchor: anchor,
      title: start ? 'Start Date' : 'End Date',
      confirmLabel: 'Done',
      previousMonthLabel: 'Previous month',
      nextMonthLabel: 'Next month',
      initial: start ? _start : _end,
      first: start ? now : _start.add(const Duration(days: 1)),
      last: start
          ? now.add(const Duration(days: 365))
          : _start.add(const Duration(days: 30)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _start.hour,
          _start.minute,
        );
        if (!_end.isAfter(_start)) _end = _start.add(const Duration(days: 7));
      } else {
        _end = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _start.hour,
          _start.minute,
        );
      }
    });
    _scheduleEstimate();
  }

  Future<void> _pickTime(BuildContext anchor) async {
    final picked = await Sheet.showAnchored<TimeOfDay>(
      context,
      anchor: anchor,
      title: context.l10n.copy026,
      child: Builder(
        builder: (sheet) => AppTimeSheet(
          initial: TimeOfDay(hour: _start.hour, minute: _start.minute),
          confirmLabel: 'Done',
          onConfirm: (t) => Navigator.of(sheet).pop(t),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = DateTime(
        _start.year,
        _start.month,
        _start.day,
        picked.hour,
        picked.minute,
      );
      _end = DateTime(
        _end.year,
        _end.month,
        _end.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _pickCta() async {
    final picked = await Sheet.show<String>(
      context,
      title: context.l10n.copy027,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final (key, label) in _ctas)
              MenuItem(
                icon: AppIcons.check,
                label: label,
                onPressed: () => Navigator.of(sheet).pop(key),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _cta = picked);
  }

  Future<void> _pickCountry() async {
    if (_pickingCountry) return;
    _pickingCountry = true;
    try {
      await _pickCountryOnce();
    } finally {
      _pickingCountry = false;
    }
  }

  Future<void> _pickCountryOnce() async {
    final countries = await readReference(ref, countriesProvider);
    if (!mounted) return;
    if (countries == null || countries.isEmpty) {
      // A failed read is asked again now, not on the backoff.
      ref.invalidate(countriesProvider);
      showAppToast(context, AdsText.countriesFailed, kind: ToastKind.error);
      return;
    }
    final picked = await Sheet.show<String>(
      context,
      title: context.l10n.eventCreateLocation,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final country in countries)
              MenuItem(
                icon: AppIcons.mapPin,
                label: country.name,
                onPressed: () => Navigator.of(sheet).pop(country.code),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _countryPicked = true;
        _audience = _audience.copyWith(country: picked);
      });
      _scheduleAudienceSize();
    }
  }

  Future<void> _submit() async {
    final minor = _budgetMinor;
    if (minor == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final headline = _headline.text.trim();
      final draft = AdDraft(
        name: headline,
        placements: _placements,
        audience: _audience,
        currency: _currency,
        budgetMinor: minor,
        startsAt: _start,
        endsAt: _end,
        postId: _story ? null : _postId,
        mediaId: _story ? _mediaId : null,
        headline: headline,
        cta: _cta,
      );
      final repo = ref.read(adsRepositoryProvider);
      final editing = _editing;
      final Campaign campaign;
      if (editing == null) {
        campaign = await repo.create(draft);
      } else {
        await repo.update(editing.id, draft);
        campaign = await repo.submit(editing.id);
      }
      ref
        ..invalidate(adsCampaignsProvider)
        ..invalidate(adsCampaignProvider(campaign.id));
      if (!mounted) return;
      if (campaign.status == CampaignStatus.approved) {
        AdPaymentRoute(id: campaign.id).pushReplacement(context);
      } else {
        CampaignReviewRoute(id: campaign.id).pushReplacement(context);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = switch (apiErrorCode(error)) {
          'budget_too_low' => 'The budget is below the minimum.',
          'audience_invalid' =>
            'Check your dates: an ad starts at least an hour from now.',
          'rate_limited' => 'You can create 10 campaigns a day.',
          _ => 'We could not send this ad. Try again.',
        };
      });
    }
  }

  void _back() {
    if (_step > 0) {
      setState(() => _step--);
    } else if (context.canPop()) {
      context.pop();
    } else {
      const AdsManagerRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gate = ref.watch(adsCampaignsProvider);
    final denied = gate.hasError && isNoAccess(gate.error!);
    final minor =
        denied &&
        gate.error is NoAccessError &&
        (gate.error! as NoAccessError).reason == 'age_band';
    final posts = ref.watch(adsOwnPostsProvider);
    final noPosts =
        !_story && _step == 0 && posts.hasValue && posts.value!.isEmpty;
    final title = widget.editId == null ? AdsText.newCampaign : 'Edit Ad';
    final next = Button(
      label: _step == _steps - 1 ? 'Submit for Review' : 'Continue',
      expand: true,
      loading: _sending,
      onPressed: _canContinue && !_sending ? _next : null,
    );
    final indicator = AppStepIndicator(
      step: _step + 1,
      steps: _steps,
      label: 'Step ${_step + 1} of $_steps · $_stepTitle',
    );
    if (!context.windowClass.isCompact &&
        !denied &&
        !_editFailed &&
        !_loadingEdit &&
        !noPosts) {
      // C84: the ad's picture fills the media side and the step stands
      // beside it (landscape) or under it (portrait), on the phone's Ground.
      final body = _stepBody(context, posts);
      return AdaptiveFormPage(
        ground: context.appColors.bgGround,
        media: _creativeMedia(context),
        header: AppHeader(title: title, onBack: _back, backLabel: AdsText.back),
        lead: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AdaptiveFormPage.partInset,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              indicator,
              const SizedBox(height: AppSpaceTokens.s16),
              body.first,
            ],
          ),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: body.skip(1).toList(),
        ),
        actions: next,
      );
    }
    return AppScreen(
      title: title,
      onBack: _back,
      backLabel: AdsText.back,
      actions: denied || noPosts ? const <Widget>[] : <Widget>[next],
      body: denied
          ? (minor
                ? const EmptyStateBody(kind: EmptyStateKind.adsMinor)
                : EmptyStateBody(
                    kind: EmptyStateKind.adsDesignerOnly,
                    onCta: () =>
                        const DesignerOnboardingRoute().push<void>(context),
                  ))
          : _editFailed
          ? AppLoadFailed(
              message: context.l10n.copy022,
              retryLabel: AdsText.retry,
              onRetry: () => context.pop(),
            )
          : _loadingEdit
          ? ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: appScrollPadding(
                context,
                const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s20,
                  AppSpaceTokens.s12,
                  AppSpaceTokens.s20,
                  AppSpaceTokens.s24,
                ),
              ),
              children: const <Widget>[
                AppBone(height: 24, width: 200),
                SizedBox(height: AppSpaceTokens.s16),
                AppBone(height: 160),
                SizedBox(height: AppSpaceTokens.s16),
                AppBone(height: 48),
              ],
            )
          : noPosts
          ? EmptyStateBody(
              kind: EmptyStateKind.adsNoPosts,
              onCta: () => const ComposerRoute().push<void>(context),
            )
          : ListView(
              padding: appScrollPadding(
                context,
                const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s20,
                  0,
                  AppSpaceTokens.s20,
                  AppSpaceTokens.s24,
                ),
              ),
              children: <Widget>[
                indicator,
                const SizedBox(height: AppSpaceTokens.s16),
                ..._stepBody(context, posts),
              ],
            ),
    );
  }

  /// The picture the ad shows: the story photo, or the promoted post's first
  /// picture (the edited ad's while its post is not loaded).
  ImageProvider? get _creativeImage => _story
      ? (_mediaPath == null ? null : seedMediaImage(_mediaPath!))
      : (_post != null && _post!.media.isNotEmpty
            ? seedMediaImage(_post!.media.first.url)
            : (_editing?.mediaUrl == null
                  ? null
                  : seedMediaImage(_editing!.mediaUrl!)));

  /// The media side of the iPad form (C84): the ad's picture, or a quiet
  /// mark until one is chosen.
  Widget _creativeMedia(BuildContext context) {
    final image = _creativeImage;
    if (image == null) {
      return Center(
        child: Icon(
          AppIcons.megaphone,
          size: 40,
          color: context.appColors.textSecondary,
        ),
      );
    }
    return YouCoverImage(image: image);
  }

  bool get _canContinue => switch (_step) {
    0 => _creativeReady && _uploadProgress == null,
    1 =>
      _audience.kind != AdAudience.interests || _audience.styleTags.isNotEmpty,
    2 => _budgetReady && !_estimating,
    _ => _budgetReady,
  };

  void _next() {
    if (_step == _steps - 1) {
      unawaited(_submit());
      return;
    }
    setState(() => _step++);
    if (_step == 2) _scheduleEstimate();
  }

  List<Widget> _stepBody(BuildContext context, AsyncValue<List<Post>> posts) =>
      switch (_step) {
        0 => _creative(context, posts),
        1 => _audienceStep(context),
        2 => _budgetStep(context),
        _ => _reviewStep(context),
      };

  Widget _title(BuildContext context, String title, [String? body]) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: type.heading.copyWith(color: colors.textPrimary)),
        if (body != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
            child: Text(
              body,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
      ],
    );
  }

  List<Widget> _creative(BuildContext context, AsyncValue<List<Post>> posts) {
    final colors = context.appColors;
    final type = context.appType;
    final headline = _headline.text.trim();
    return <Widget>[
      _title(
        context,
        'Choose What to Promote',
        'People see it labelled Sponsored.',
      ),
      Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          AppChip(
            label: context.l10n.copy028,
            selected: !_story,
            onPressed: () => setState(() => _story = false),
          ),
          AppChip(
            label: context.l10n.storyModeStory,
            selected: _story,
            onPressed: () => setState(() => _story = true),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      if (_story)
        _storyPicker(context)
      else
        switch (posts) {
          AsyncData(:final value) => _postGrid(context, value),
          AsyncError() => YouLoadFailed(
            message: context.l10n.copy029,
            retryLabel: AdsText.retry,
            onRetry: () => ref.invalidate(adsOwnPostsProvider),
          ),
          _ => const AppBone(height: 160),
        },
      const SizedBox(height: AppSpaceTokens.s16),
      AppTextField(
        label: context.l10n.modelHeadline,
        controller: _headline,
        maxLength: 40,
        hintText: 'Ankara wrap dress, made to measure',
      ),
      Padding(
        padding: const EdgeInsets.only(
          top: AppSpaceTokens.s4,
          bottom: AppSpaceTokens.s8,
        ),
        child: Text(
          '${headline.length} of 40 characters',
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
      ),
      AppSelectField(
        label: context.l10n.copy027,
        value: _ctas.firstWhere((c) => c.$1 == _cta).$2,
        onPressed: _pickCta,
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
          child: AppBanner(message: _error!, tone: BannerTone.error),
        ),
    ];
  }

  /// Your posts as the picture grid in three columns; the chosen one carries
  /// the accent frame.
  Widget _postGrid(BuildContext context, List<Post> posts) => GridView.builder(
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    physics: const NeverScrollableScrollPhysics(),
    gridDelegate: photoGridDelegate(columns: 3),
    itemCount: posts.length,
    itemBuilder: (context, index) {
      final post = posts[index];
      return ReelGridTile(
        kind: ReelGridKind.post,
        image: post.media.isEmpty ? null : seedMediaImage(post.media.first.url),
        semanticLabel: post.caption,
        selected: post.id == _postId,
        onPressed: () => setState(() {
          _postId = post.id;
          _post = post;
          if (_headline.text.isEmpty) {
            _headline.text = _headlineOf(post.caption);
          }
        }),
      );
    },
  );

  /// The creative slot; while the photo uploads, the line beside it says how
  /// far it is, or that the safety check is starting after a quiet spell
  /// (the slot itself shows only the photo).
  Widget _storyPicker(BuildContext context) {
    final progress = _uploadProgress;
    final l10n = context.l10n;
    return Row(
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        UploadSlot(
          label: progress == null
              ? 'Add Photo'
              : _safetyStarting
              ? 'Starting Safety Check'
              : 'Uploading',
          image: _mediaPath == null ? null : seedMediaImage(_mediaPath!),
          onPressed: progress == null ? _pickPhoto : null,
          onRemove: _mediaId == null
              ? null
              : () => setState(() {
                  _mediaId = null;
                  _mediaPath = null;
                }),
        ),
        if (progress != null)
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                _safetyStarting
                    ? l10n.uploadSafetyStarting
                    : l10n.storyUploading((progress * 100).round()),
                key: const ValueKey<String>('ad-creative-status'),
                style: context.appType.caption.copyWith(
                  color: context.appColors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _audienceStep(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final country = _countryName(_audience.country);
    return <Widget>[
      _title(
        context,
        'Who Should See It',
        'Choose the people most likely to love your work.',
      ),
      AudienceSelector(
        selected: _audience.kind,
        onChanged: (k) {
          setState(() => _audience = _audience.copyWith(kind: k));
          _scheduleAudienceSize();
        },
        labels: const <AdAudience, String>{
          AdAudience.everyone: 'Everyone',
          AdAudience.followers: 'Followers',
          AdAudience.interests: 'Interests',
        },
        descriptions: const <AdAudience, String>{
          AdAudience.everyone: 'Anyone who uses Apparule in your area.',
          AdAudience.followers: 'People who already follow you.',
          AdAudience.interests:
              'People who like what you make, like Ankara or Aso Oke.',
        },
      ),
      if (_audience.kind == AdAudience.interests) ...<Widget>[
        const SizedBox(height: AppSpaceTokens.s12),
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            for (final tag in _interests)
              AppChip(
                label: tag,
                selected: _audience.styleTags.contains(tag),
                onPressed: () => setState(() {
                  final tags = <String>[..._audience.styleTags];
                  if (tags.contains(tag)) {
                    tags.remove(tag);
                  } else {
                    tags.add(tag);
                  }
                  _audience = _audience.copyWith(styleTags: tags);
                  _scheduleAudienceSize();
                }),
              ),
          ],
        ),
      ],
      const SizedBox(height: AppSpaceTokens.s16),
      Row(
        children: <Widget>[
          Expanded(
            child: AppSelectField(
              label: context.l10n.eventCreateLocation,
              value: country,
              onPressed: _pickCountry,
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s16),
          const Expanded(
            child: AppSelectField(
              label: 'Age Range',
              value: '18 and over',
              onPressed: null,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      _audienceSizeRow(context),
      const SizedBox(height: AppSpaceTokens.s12),
      const AppBannerRow(
        icon: AppIcons.bell,
        title: 'Your audience is a rule, never a list',
        message:
            'We never see who is in it. Narrow it to reach the people '
            'most likely to order.',
      ),
      if (_audience.kind == AdAudience.interests && _audience.styleTags.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
          child: Text(
            'Pick at least one interest.',
            style: type.caption.copyWith(color: colors.stateDanger),
          ),
        ),
    ];
  }

  /// "About 18.4k people can see this", or "Under 1,000 people can see
  /// this" for a small audience (D78).
  Widget _audienceSizeRow(BuildContext context) {
    final colors = context.appColors;
    final size = _audienceSize;
    if (size == null && !_sizeFailed) return const AppBone(height: 20);
    final text = _sizeFailed || size == null
        ? 'The audience size is not available right now.'
        : size.isUnder
        ? 'Under 1,000 people can see this'
        : 'About ${formatCount(size.about!)} people can see this';
    return Row(
      children: <Widget>[
        Icon(AppIcons.users, size: 18, color: colors.textSecondary),
        const SizedBox(width: AppSpaceTokens.s8),
        Expanded(
          child: Text(
            text,
            style: context.appType.label.copyWith(color: colors.textPrimary),
          ),
        ),
      ],
    );
  }

  List<Widget> _budgetStep(BuildContext context) {
    final card = _card;
    final minor = _budgetMinor;
    final below = minor != null && card != null && minor < card.minimumMinor;
    final minimumText = card == null || _currency.isEmpty
        ? null
        : formatMoney(card.minimumMinor, currency: _currency);
    final name = adCurrencyName(_currency);
    final symbol = currencySymbol(_currency);
    return <Widget>[
      _title(context, 'Set Budget and Dates'),
      Builder(
        builder: (field) => AppSelectField(
          label: context.l10n.copy025,
          value: _currency.isEmpty ? null : '$name ($symbol)',
          hintText: AdsText.chooseCurrency,
          onPressed: () => _pickCurrency(field),
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      MoneyInput(
        label: context.l10n.copy032,
        controller: _budget,
        currency: _currency,
        leading: true,
        helperText: minimumText == null ? null : 'Minimum $minimumText',
        errorText: below ? 'The minimum is $minimumText' : null,
        onChanged: (v) {
          setState(() => _budgetMinor = v);
          _scheduleEstimate();
        },
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      Row(
        children: <Widget>[
          Expanded(
            child: Builder(
              builder: (field) => AppSelectField(
                label: context.l10n.copy033,
                value: _dateText(_start),
                onPressed: () => _pickDate(field, start: true),
              ),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s16),
          Expanded(
            child: Builder(
              builder: (field) => AppSelectField(
                label: context.l10n.copy034,
                value: _dateText(_end),
                onPressed: () => _pickDate(field, start: false),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      Builder(
        builder: (field) => AppSelectField(
          label: context.l10n.copy026,
          value: AppTimeSheet.formatTime(
            TimeOfDay(hour: _start.hour, minute: _start.minute),
          ),
          onPressed: () => _pickTime(field),
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s24),
      EstimatePanel(
        currency: _currency,
        budgetMinor: below ? 0 : (minor ?? 0),
        estimate: below ? null : _estimate,
        loading: _estimating && !below,
      ),
    ];
  }

  String _dateText(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  List<Widget> _reviewStep(BuildContext context) {
    final minor = _budgetMinor ?? 0;
    final vat = _estimate?.vat ?? AdVat.none;
    final headline = _headline.text.trim();
    final colors = context.appColors;
    final type = context.appType;
    final image = _creativeImage;
    final startTime = AppTimeSheet.formatTime(
      TimeOfDay(hour: _start.hour, minute: _start.minute),
    );
    final tags = _audience.kind == AdAudience.interests
        ? _audience.styleTags.join(', ')
        : '';
    final countryName = _countryName(_audience.country);
    final audience =
        '${switch (_audience.kind) {
          AdAudience.everyone => 'Everyone',
          AdAudience.followers => 'Followers',
          AdAudience.interests => 'Interests',
        }}'
        '${tags.isEmpty ? '' : ' · $tags'} · $countryName';
    return <Widget>[
      Row(
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.bgRaised,
              borderRadius: BorderRadius.circular(context.appRadii.md),
            ),
            child: image == null
                ? null
                : Image(image: image, fit: BoxFit.cover),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.label.copyWith(color: colors.textPrimary),
                ),
                Text(
                  '${_story ? 'Story' : 'Feed Post'} · Sponsored',
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      AdSummaryRow(label: context.l10n.copy035, value: audience),
      AdSummaryRow(
        label: context.l10n.copy013,
        value: '${_start.day} to ${_dateText(_end)}, $startTime',
      ),
      AdSummaryRow(
        label: context.l10n.requestBudgetLabel,
        value: formatMoney(minor, currency: _currency),
      ),
      AdSummaryRow(
        label: vatLabel(vat),
        value: formatMoney(vat.amountMinor, currency: _currency),
      ),
      AdSummaryRow(
        label: context.l10n.ticketTotal,
        emphasis: true,
        value: formatMoney(minor + vat.amountMinor, currency: _currency),
      ),
      if (vatReasonLine(vat) != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s4,
            AppSpaceTokens.s16,
            0,
          ),
          child: Text(
            vatReasonLine(vat)!,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        ),
      const SizedBox(height: AppSpaceTokens.s16),
      const AppBannerRow(
        icon: AppIcons.bell,
        title: 'Ad review takes up to a day',
        message:
            'We check every ad before it runs. You pay once it is '
            'approved.',
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
          child: AppBanner(message: _error!, tone: BannerTone.error),
        ),
    ];
  }
}

/// What the creative slot says when its photo did not go up. Only a photo the
/// gate judged is called unusable, in the gate's own sentence; a pause or a
/// limit gives the API's sentence, which names when to try again; a safety
/// check that did not answer, a lost connection or any other failure says
/// what happened.
String creativeUploadError(Object error) {
  if (error is RateLimitedError) return error.message;
  final code = apiErrorCode(error);
  if (error is ApiFailure) {
    if (code != null && code.startsWith('refused')) {
      return code != 'refused' && error.message.isNotEmpty
          ? error.message
          : 'That photo could not be used. Pick another.';
    }
    if (code == 'capability_unavailable') {
      return '${Capability.uploadsImages.unavailableTitle}.';
    }
    if (error.status == 503) {
      return 'The safety check isn’t answering, so nothing was stored. '
          'Try again in a few minutes.';
    }
  }
  if (error is DioException && error.response == null) {
    return 'The photo didn’t upload. Check your connection and try again.';
  }
  return 'The photo didn’t upload. Try again.';
}
