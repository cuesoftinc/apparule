import 'dart:async';

import 'package:apparule/l10n/generated/app_localizations_en.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_time_sheet.dart';
import 'package:apparule/src/core/ui/audience_selector.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/currency_picker.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/upload_failure_text.dart';
import 'package:apparule/src/core/ui/upload_slot.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:apparule/src/features/ads/presentation/iap_tier_picker.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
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

/// The interest tags the audience can name; the tag is the stored value.
const List<String> _interests = <String>[
  'Ankara', // l10n-ok
  'Aso Oke', // l10n-ok
  'Bridal', // l10n-ok
  'Menswear', // l10n-ok
  'Lace', // l10n-ok
  'Streetwear', // l10n-ok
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
      // On iOS the budget is one of the App Store's tiers, priced by the store.
      var offers = const <IapOffer>[];
      if (ref.read(iapActiveProvider)) {
        try {
          offers = (await ref.read(iapOffersProvider.future)).offers;
        } on Object {
          // The Budget step then says the App Store is unavailable.
        }
      }
      if (!mounted) return;
      setState(() {
        _card = card;
        _currency = card.currency;
        // No currency of the advertiser's own: they choose one first.
        if (card.currency.isEmpty) return;
        if (_budgetMinor == null) {
          final first = offers
              .where((o) => o.budgetMinor >= card.minimumMinor)
              .firstOrNull;
          if (ref.read(iapActiveProvider) && first == null) return;
          _budgetMinor = first?.budgetMinor ?? card.minimumMinor;
          _budget.text = _fieldAmount(_budgetMinor!, card.currency);
        }
      });
      if (card.currency.isNotEmpty) _scheduleEstimate();
    } on Object {
      // The Budget step reports a missing rate card.
    }
  }

  String _stepTitle(AppLocalizations l10n) => <String>[
    l10n.adsStepCreative,
    l10n.adsStepAudience,
    l10n.adsStepBudget,
    l10n.adsStepReview,
  ][_step];

  /// The audience country's name, its code until the names arrive, or
  /// Everywhere when the ad names no country.
  String _countryName(String? code) {
    if (code == null) return context.l10n.adsEverywhere;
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
        minor >= card.minimumMinor &&
        // iOS sells a budget only as an App Store tier.
        (!ref.read(iapActiveProvider) ||
            _iapOffers.any((o) => o.budgetMinor == minor));
  }

  List<IapOffer> get _iapOffers => ref.read(iapActiveProvider)
      ? (ref.read(iapOffersProvider).value?.offers ?? const <IapOffer>[])
      : const <IapOffer>[];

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
        _error = creativeUploadError(error, l10n: context.l10n);
      });
    }
  }

  Future<void> _pickCurrency(BuildContext anchor) async {
    final options = adCurrencyChoices(context.l10n, _card);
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
      title: start ? context.l10n.copy033 : context.l10n.copy034,
      confirmLabel: context.l10n.adsDone,
      previousMonthLabel: context.l10n.bookingPreviousMonth,
      nextMonthLabel: context.l10n.bookingNextMonth,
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
          confirmLabel: context.l10n.adsDone,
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
            for (final key in adCtaKeys)
              MenuItem(
                icon: AppIcons.check,
                label: adsCtaName(context.l10n, key),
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
      showAppToast(
        context,
        context.l10n.adsCountriesFailed,
        kind: ToastKind.error,
      );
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
      final l10n = context.l10n;
      setState(() {
        _sending = false;
        _error = switch (apiErrorCode(error)) {
          'budget_too_low' => l10n.adsErrBudgetLow,
          'audience_invalid' => l10n.adsErrDates,
          'rate_limited' => l10n.adsErrRateLimited,
          _ => l10n.adsErrSendFailed,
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
    final title = widget.editId == null
        ? context.l10n.adsNewCampaign
        : context.l10n.copy050;
    final next = Button(
      label: _step == _steps - 1
          ? context.l10n.adsSubmitForReview
          : context.l10n.adsContinue,
      expand: true,
      loading: _sending,
      onPressed: _canContinue && !_sending ? _next : null,
    );
    final indicator = AppStepIndicator(
      step: _step + 1,
      steps: _steps,
      label: context.l10n.adsStepIndicator(
        '${_step + 1}',
        '$_steps',
        _stepTitle(context.l10n),
      ),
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
        header: AppHeader(
          title: title,
          onBack: _back,
          backLabel: context.l10n.screenBackLabel,
        ),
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
      backLabel: context.l10n.screenBackLabel,
      actionPlacement: AppActionPlacement.footer,
      actions: denied || noPosts || _editFailed || _loadingEdit
          ? const <Widget>[]
          : <Widget>[next],
      body: Builder(
        builder: (context) => denied
            ? (minor
                  ? const EmptyStateBody(kind: EmptyStateKind.adsMinor)
                  : EmptyStateBody(
                      kind: EmptyStateKind.adsDesignerOnly,
                      onCta: () =>
                          const DesignerOnboardingRoute().push<void>(context),
                    ))
            : _editFailed
            ? Center(
                child: StateMessage.loadFailed(
                  context,
                  message: context.l10n.copy022,
                  onRetry: () => context.pop(),
                ),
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
                  Skeleton.bone(height: 24, width: 200),
                  SizedBox(height: AppSpaceTokens.s16),
                  Skeleton.bone(height: 160),
                  SizedBox(height: AppSpaceTokens.s16),
                  Skeleton.bone(height: 48),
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
                  const AppScreenTail(),
                ],
              ),
      ),
    );
  }

  /// The picture the ad shows: the story photo, or the promoted post's first
  /// picture (the edited ad's while its post is not loaded).
  ImageProvider? get _creativeImage => _story
      ? (_mediaPath == null
            ? null
            : seedMediaImage(_mediaPath!, width: ImageWidth.card))
      : (_post != null && _post!.media.isNotEmpty
            ? seedMediaImage(
                _post!.media.first.url,
                width: ImageWidth.card,
                rungs: _post!.media.first.rungs,
              )
            : (_editing?.mediaUrl == null
                  ? null
                  : seedMediaImage(
                      _editing!.mediaUrl!,
                      width: ImageWidth.card,
                    )));

  /// The media side of the iPad form (C84): the ad's picture, or a quiet
  /// mark until one is chosen.
  Widget _creativeMedia(BuildContext context) {
    final image = _creativeImage;
    if (image == null) {
      return Center(
        child: Icon(
          AppIcons.megaphone,
          size: AppIconTokens.xxl,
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
        context.l10n.adsChoosePromote,
        context.l10n.adsSponsoredLabelled,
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
            retryLabel: context.l10n.screenRetry,
            onRetry: () => ref.invalidate(adsOwnPostsProvider),
          ),
          _ => const Skeleton.bone(height: 160),
        },
      const SizedBox(height: AppSpaceTokens.s16),
      AppTextField(
        label: context.l10n.modelHeadline,
        controller: _headline,
        maxLength: 40,
        hintText: context.l10n.adsHeadlineHint,
      ),
      Padding(
        padding: const EdgeInsets.only(
          top: AppSpaceTokens.s4,
          bottom: AppSpaceTokens.s8,
        ),
        child: Text(
          context.l10n.adsHeadlineCount('${headline.length}'),
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
      ),
      AppSelectField(
        label: context.l10n.copy027,
        value: adsCtaName(context.l10n, _cta),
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
        image: post.media.isEmpty
            ? null
            : seedMediaImage(
                post.media.first.url,
                width: ImageWidth.tile,
                rungs: post.media.first.rungs,
              ),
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
              ? l10n.adsAddPhoto
              : _safetyStarting
              ? l10n.adsStartingSafetyCheck
              : l10n.adsUploading,
          image: _mediaPath == null
              ? null
              : seedMediaImage(_mediaPath!, width: ImageWidth.card),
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
        context.l10n.adsWhoShouldSee,
        context.l10n.adsWhoSubtitle,
      ),
      AudienceSelector(
        selected: _audience.kind,
        onChanged: (k) {
          setState(() => _audience = _audience.copyWith(kind: k));
          _scheduleAudienceSize();
        },
        labels: <AdAudience, String>{
          AdAudience.everyone: context.l10n.storyAudienceEveryone,
          AdAudience.followers: context.l10n.storyAudienceFollowers,
          AdAudience.interests: context.l10n.adsAudienceInterests,
        },
        descriptions: <AdAudience, String>{
          AdAudience.everyone: context.l10n.adsAudienceEveryoneDesc,
          AdAudience.followers: context.l10n.adsAudienceFollowersDesc,
          AdAudience.interests: context.l10n.adsAudienceInterestsDesc,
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
                label: adsInterestLabel(context.l10n, tag),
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
          Expanded(
            child: AppSelectField(
              label: context.l10n.adsAgeRange,
              value: context.l10n.adsAgeOver18,
              onPressed: null,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      _audienceSizeRow(context),
      const SizedBox(height: AppSpaceTokens.s12),
      AppBannerRow(
        icon: AppIcons.bell,
        title: context.l10n.adsAudienceRuleTitle,
        message: context.l10n.adsAudienceRuleBody,
      ),
      if (_audience.kind == AdAudience.interests && _audience.styleTags.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
          child: Text(
            context.l10n.adsPickInterest,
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
    if (size == null && !_sizeFailed) return const Skeleton.bone(height: 20);
    final text = _sizeFailed || size == null
        ? context.l10n.adsAudienceSizeUnavailable
        : size.isUnder
        ? context.l10n.adsAudienceUnder
        : context.l10n.adsAudienceAbout(formatCount(size.about!));
    return Row(
      children: <Widget>[
        Icon(
          AppIcons.users,
          size: AppIconTokens.compact,
          color: colors.textSecondary,
        ),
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
    final name = adCurrencyName(context.l10n, _currency);
    final symbol = currencySymbol(_currency);
    final apple = ref.watch(iapActiveProvider);
    final offers = apple
        ? (ref.watch(iapOffersProvider).value?.offers ?? const <IapOffer>[])
        : const <IapOffer>[];
    final price = apple
        ? offers.where((o) => o.budgetMinor == minor).firstOrNull?.price
        : null;
    return <Widget>[
      _title(context, context.l10n.adsSetBudgetDates),
      Builder(
        builder: (field) => AppSelectField(
          label: context.l10n.copy025,
          value: _currency.isEmpty ? null : '$name ($symbol)',
          hintText: context.l10n.adsChooseCurrency,
          onPressed: () => _pickCurrency(field),
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      if (apple) ...<Widget>[
        Text(
          context.l10n.copy032,
          style: context.appType.label.copyWith(
            color: context.appColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        if (offers.isEmpty)
          Text(
            context.l10n.adsIapUnavailable,
            style: context.appType.caption.copyWith(
              color: context.appColors.stateDanger,
            ),
          )
        else
          IapTierPicker(
            offers: offers,
            budgetMinor: minor,
            onChanged: (o) {
              setState(() => _budgetMinor = o.budgetMinor);
              _scheduleEstimate();
            },
          ),
      ] else
        MoneyInput(
          label: context.l10n.copy032,
          hintText: context.l10n.fieldHintAmount,
          controller: _budget,
          currency: _currency,
          leading: true,
          helperText: minimumText == null
              ? null
              : context.l10n.adsMinimumHelper(minimumText),
          errorText: below
              ? context.l10n.adsMinimumError(minimumText ?? '')
              : null,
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
        price: price,
        credit: creditSplitFor(
          ref,
          currency: _currency,
          budgetMinor: below ? 0 : (minor ?? 0),
          vatRateBps: _estimate?.vat.rateBps ?? 0,
          apple: ref.watch(iapActiveProvider),
        ),
      ),
      AdCreditNote(
        currency: _currency,
        budgetMinor: below ? 0 : (minor ?? 0),
        vatRateBps: _estimate?.vat.rateBps ?? 0,
      ),
    ];
  }

  String _dateText(DateTime d) => adsDayMonthYear(context.l10n, d);

  List<Widget> _reviewStep(BuildContext context) {
    final minor = _budgetMinor ?? 0;
    final apple = ref.watch(iapActiveProvider);
    // The App Store collects any tax on iOS: no VAT line, and its own price.
    final split = creditSplitFor(
      ref,
      currency: _currency,
      budgetMinor: minor,
      vatRateBps: _estimate?.vat.rateBps ?? 0,
      apple: apple,
    );
    final vat = apple
        ? AdVat.none
        : split.used
        ? AdVat(
            rateBps: _estimate?.vat.rateBps ?? 0,
            amountMinor: split.vatMinor,
            reason: _estimate?.vat.reason ?? '',
          )
        : (_estimate?.vat ?? AdVat.none);
    final applePrice = apple && !split.used
        ? _iapOffers.where((o) => o.budgetMinor == minor).firstOrNull?.price
        : null;
    final headline = _headline.text.trim();
    final colors = context.appColors;
    final type = context.appType;
    final image = _creativeImage;
    final startTime = AppTimeSheet.formatTime(
      TimeOfDay(hour: _start.hour, minute: _start.minute),
    );
    final tags = _audience.kind == AdAudience.interests
        ? _audience.styleTags
              .map((tag) => adsInterestLabel(context.l10n, tag))
              .join(', ')
        : '';
    final countryName = _countryName(_audience.country);
    final audience =
        '${switch (_audience.kind) {
          AdAudience.everyone => context.l10n.storyAudienceEveryone,
          AdAudience.followers => context.l10n.storyAudienceFollowers,
          AdAudience.interests => context.l10n.adsAudienceInterests,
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
                  _story
                      ? context.l10n.adsReviewKindStory
                      : context.l10n.adsReviewKindFeed,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      AppFlatRow.valueLine(title: context.l10n.copy035, value: audience),
      AppFlatRow.valueLine(
        title: context.l10n.copy013,
        value: context.l10n.adsReviewDates(
          '${_start.day}',
          _dateText(_end),
          startTime,
        ),
      ),
      AppFlatRow.valueLine(
        title: context.l10n.requestBudgetLabel,
        value: formatMoney(minor, currency: _currency),
      ),
      if (!apple)
        AppFlatRow.valueLine(
          title: vatLabel(context.l10n, vat),
          value: formatMoney(vat.amountMinor, currency: _currency),
        ),
      if (split.used)
        AppFlatRow.valueLine(
          title: context.l10n.adsPromotionCredit,
          value: '−${formatMoney(split.credit, currency: _currency)}',
        ),
      AppFlatRow.valueLine(
        title: context.l10n.ticketTotal,
        emphasis: true,
        value:
            applePrice ??
            formatMoney(
              split.used
                  ? split.cash + vat.amountMinor
                  : minor + vat.amountMinor,
              currency: _currency,
            ),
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
      AppBannerRow(
        icon: AppIcons.bell,
        title: context.l10n.adsReviewTakesDay,
        message: context.l10n.adsReviewTakesDayBody,
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
          child: AppBanner(message: _error!, tone: BannerTone.error),
        ),
    ];
  }
}

/// What the creative slot says when its photo did not go up, read through
/// the one upload mapping (`uploadFailureOf`). Only a photo the gate judged,
/// or one that can never go, is called unusable, in the gate's own sentence;
/// a pause or a limit gives the API's sentence, which names when to try
/// again; a safety check that did not answer, a lost connection or any other
/// failure says what happened.
String creativeUploadError(Object error, {AppLocalizations? l10n}) {
  final text = l10n ?? AppLocalizationsEn();
  final failure = uploadFailureOf(error);
  return switch (failure.kind) {
    UploadFailureKind.refused ||
    UploadFailureKind.file => failure.serverMessage ?? text.adsUploadUnusable,
    UploadFailureKind.capability => '${text.capabilityOffUploadsImagesTitle}.',
    UploadFailureKind.starting => text.adsUploadSafetyDown,
    UploadFailureKind.unavailable when failure.status == 503 =>
      failure.reason == null || failure.reason == 'moderation_unavailable'
          ? text.adsUploadSafetyDown
          : uploadFailureText(text, failure),
    UploadFailureKind.offline => text.adsUploadOffline,
    UploadFailureKind.unknown => text.adsUploadFailed,
    _ => uploadFailureText(text, failure),
  };
}
