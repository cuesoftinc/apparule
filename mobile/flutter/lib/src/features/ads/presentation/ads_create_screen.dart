import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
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
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/underline_select.dart';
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
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The own posts a campaign can promote.
final FutureProvider<List<Post>> adsOwnPostsProvider =
    FutureProvider.autoDispose<List<Post>>((ref) async {
      final viewer = await ref.watch(adsViewerProvider.future);
      if (!viewer.isDesigner) return const <Post>[];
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

const List<(String, String)> _countries = <(String, String)>[
  ('NG', 'Nigeria'),
  ('GH', 'Ghana'),
  ('KE', 'Kenya'),
  ('ZA', 'South Africa'),
  ('GB', 'United Kingdom'),
  ('US', 'United States'),
];

/// What an audience with no country reaches.
const String _everywhere = 'Everywhere';

const List<(String, String)> _ctas = <(String, String)>[
  ('view_look', 'Shop the Look'),
  ('request_look', 'Request This Look'),
  ('view_profile', 'View Profile'),
];

/// The currency's name as the picker shows it, or its symbol when unnamed.
String _currencyName(String code) => currencyChoiceFor(code).name;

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
  final TextEditingController _headline = TextEditingController();
  String _cta = 'view_look';
  AudienceDraft _audience = const AudienceDraft(
    kind: AdAudience.interests,
    styleTags: <String>['Ankara'],
  );

  /// The campaign's currency: the viewer's own when ads offer it, else the
  /// one the rate card answers in; empty until one is known or picked.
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
  bool _cardFailed = false;
  bool _picked = false;
  bool _countryPicked = false;

  static DateTime _defaultStart() {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 9);
  }

  @override
  void initState() {
    super.initState();
    _headline.addListener(() => setState(() {}));
    if (widget.editId == null) {
      // The account's own country once it is known, until one is picked.
      _audience = _audienceIn(ref.read(accountCountryProvider));
      ref.listenManual<String?>(accountCountryProvider, (_, country) {
        if (_countryPicked || _audience.country == _pickable(country)) return;
        setState(() => _audience = _audienceIn(country));
        _scheduleAudienceSize();
      });
      _currency = ref.read(viewerCurrencyProvider) ?? '';
      unawaited(_loadCard(_currency));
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

  Future<void> _loadCard(String currency) async {
    if (_cardFailed) setState(() => _cardFailed = false);
    try {
      final card = await _fetchCard(currency);
      if (!mounted) return;
      setState(() {
        _card = card;
        if (!_picked && _editing == null) _currency = card.currency;
        // A card with no currency names no price: the viewer picks one.
        if (_budgetMinor == null && _currency.isNotEmpty) {
          _budgetMinor = card.minimumMinor;
          _budget.text = _fieldAmount(card.minimumMinor, _currency);
        }
      });
      _scheduleEstimate();
    } on Object {
      // The Budget step offers to load the rate card again.
      if (mounted) setState(() => _cardFailed = true);
    }
  }

  /// The rate card in [currency]; when that is the viewer's own and ads do
  /// not offer it (or it is unknown), the card the server answers with.
  Future<RateCard> _fetchCard(String currency) async {
    final ads = ref.read(adsRepositoryProvider);
    if (currency.isEmpty) return ads.rateCard();
    try {
      return await ads.rateCard(currency: currency);
    } on Object {
      if (_editing != null || _picked) rethrow;
      return ads.rateCard();
    }
  }

  /// The audience as drafted, reaching [country] when the picker offers it.
  AudienceDraft _audienceIn(String? country) => AudienceDraft(
    kind: _audience.kind,
    styleTags: _audience.styleTags,
    country: _pickable(country),
  );

  /// [country] when the Location picker offers it, else null (everywhere).
  static String? _pickable(String? country) =>
      _countries.any((c) => c.$1 == country) ? country : null;

  /// The Location picker's name for the audience's country; null for none.
  String? get _countryName {
    for (final (code, name) in _countries) {
      if (code == _audience.country) return name;
    }
    return null;
  }

  String get _stepTitle => _stepLabels.split('|')[_step];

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
        _currency.isNotEmpty &&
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
    if (minor == null || minor <= 0) {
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
          );
      if (!mounted) return;
      setState(() {
        _mediaId = id;
        _uploadProgress = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _mediaPath = null;
        _uploadProgress = null;
        _error = 'That photo could not be used. Pick another.';
      });
    }
  }

  /// The currencies the picker offers: the rate card's payable ones, else
  /// the campaign's own; empty when neither is known.
  List<CurrencyChoice> get _currencyOptions {
    final options = <CurrencyChoice>[
      for (final c
          in _card?.currencies.where((c) => c.available) ??
              const <AdCurrency>[])
        currencyChoiceFor(c.code),
    ];
    if (options.isEmpty && _currency.isNotEmpty) {
      options.add(currencyChoiceFor(_currency));
    }
    return options;
  }

  Future<void> _pickCurrency() async {
    final options = _currencyOptions;
    if (options.isEmpty) return;
    final picked = await Sheet.show<String>(
      context,
      title: 'Currency',
      child: CurrencyPicker(
        selected: _currency,
        options: options,
        onChanged: (c) => Navigator.of(context).pop(c),
      ),
    );
    if (picked == null || picked == _currency || !mounted) return;
    setState(() {
      _picked = true;
      _currency = picked;
      _budgetMinor = null;
      _budget.clear();
      _estimate = null;
    });
    await _loadCard(picked);
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final picked = await showAppDateSheet(
      context,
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

  Future<void> _pickTime() async {
    final picked = await Sheet.show<TimeOfDay>(
      context,
      title: 'Start Time',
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
      title: 'Button',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (key, label) in _ctas)
            MenuItem(
              icon: AppIcons.check,
              label: label,
              onPressed: () => Navigator.of(context).pop(key),
            ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _cta = picked);
  }

  Future<void> _pickCountry() async {
    final picked = await Sheet.show<String>(
      context,
      title: 'Location',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (code, name) in _countries)
            MenuItem(
              icon: AppIcons.mapPin,
              label: name,
              onPressed: () => Navigator.of(context).pop(code),
            ),
        ],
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
    return AppScreen(
      title: widget.editId == null ? AdsText.newCampaign : 'Edit Ad',
      onBack: _back,
      backLabel: AdsText.back,
      actions: denied || noPosts
          ? const <Widget>[]
          : <Widget>[
              Button(
                label: _step == _steps - 1 ? 'Submit for Review' : 'Continue',
                expand: true,
                loading: _sending,
                onPressed: _canContinue && !_sending ? _next : null,
              ),
            ],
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
              message: 'Could not load this campaign',
              retryLabel: AdsText.retry,
              onRetry: () => context.pop(),
            )
          : _loadingEdit
          ? ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: appScrollPadding(
                context,
                const EdgeInsets.fromLTRB(20, 12, 20, 24),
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
                const EdgeInsets.fromLTRB(20, 0, 20, 24),
              ),
              children: <Widget>[
                AppStepIndicator(
                  step: _step + 1,
                  steps: _steps,
                  label: 'Step ${_step + 1} of $_steps · $_stepTitle',
                ),
                const SizedBox(height: AppSpaceTokens.s16),
                ..._stepBody(context, posts),
              ],
            ),
    );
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
            padding: const EdgeInsets.only(top: 4),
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
            label: 'Feed Post',
            selected: !_story,
            onPressed: () => setState(() => _story = false),
          ),
          AppChip(
            label: 'Story',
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
          AsyncError() => AppLoadFailed(
            message: 'Could not load your posts',
            retryLabel: AdsText.retry,
            onRetry: () => ref.invalidate(adsOwnPostsProvider),
          ),
          _ => const AppBone(height: 160),
        },
      const SizedBox(height: AppSpaceTokens.s16),
      AppTextField(
        label: 'Headline',
        controller: _headline,
        maxLength: 40,
        hintText: 'Ankara wrap dress, made to measure',
      ),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(
          '${headline.length} of 40 characters',
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
      ),
      UnderlineSelect(
        label: 'Button',
        value: _ctas.firstWhere((c) => c.$1 == _cta).$2,
        onPressed: _pickCta,
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AppBanner(message: _error!, tone: BannerTone.error),
        ),
    ];
  }

  /// Your posts as a grid of three equal columns (4:5 tiles on one gap); the
  /// chosen one carries the accent frame.
  Widget _postGrid(BuildContext context, List<Post> posts) {
    final colors = context.appColors;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpaceTokens.s8,
      crossAxisSpacing: AppSpaceTokens.s8,
      childAspectRatio: 4 / 5,
      children: <Widget>[
        for (final post in posts)
          AppTapArea(
            onPressed: () => setState(() {
              _postId = post.id;
              _post = post;
              if (_headline.text.isEmpty) {
                _headline.text = _headlineOf(post.caption);
              }
            }),
            radius: BorderRadius.circular(context.appRadii.md),
            semanticLabel: post.caption,
            selected: post.id == _postId,
            builder: (context, state) => Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(context.appRadii.md),
                border: Border.all(
                  color: post.id == _postId
                      ? colors.accentDefault
                      : Colors.transparent,
                  width: 3,
                ),
                color: colors.bgRaised,
              ),
              child: post.media.isEmpty
                  ? null
                  : Image(
                      image: seedMediaImage(post.media.first.url),
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                    ),
            ),
          ),
      ],
    );
  }

  Widget _storyPicker(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: UploadSlot(
      label: _uploadProgress == null ? 'Add Photo' : 'Uploading',
      image: _mediaPath == null ? null : seedMediaImage(_mediaPath!),
      onPressed: _uploadProgress == null ? _pickPhoto : null,
      onRemove: _mediaId == null
          ? null
          : () => setState(() {
              _mediaId = null;
              _mediaPath = null;
            }),
    ),
  );

  List<Widget> _audienceStep(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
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
            child: UnderlineSelect(
              label: 'Location',
              value: _countryName,
              hintText: _everywhere,
              onPressed: _pickCountry,
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s16),
          const Expanded(
            child: UnderlineSelect(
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
          padding: const EdgeInsets.only(top: 8),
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
    if (card == null || _currencyOptions.isEmpty) {
      return <Widget>[
        _title(context, 'Set Budget and Dates'),
        if (_cardFailed || card != null)
          AppLoadFailed(
            message: 'Could not load ad prices',
            retryLabel: AdsText.retry,
            onRetry: () => unawaited(_loadCard(_currency)),
          )
        else ...const <Widget>[
          AppBone(height: 48),
          SizedBox(height: AppSpaceTokens.s16),
          AppBone(height: 48),
        ],
      ];
    }
    final minor = _budgetMinor;
    final priced = _currency.isNotEmpty;
    final below = priced && minor != null && minor < card.minimumMinor;
    final minimumText = priced
        ? formatMoney(card.minimumMinor, currency: _currency)
        : null;
    final name = _currencyName(_currency);
    final symbol = currencySymbol(_currency);
    return <Widget>[
      _title(context, 'Set Budget and Dates'),
      UnderlineSelect(
        label: 'Currency',
        value: priced ? '$name ($symbol)' : null,
        hintText: 'Choose a currency',
        onPressed: _pickCurrency,
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      if (priced) ...<Widget>[
        MoneyInput(
          label: 'Total Budget',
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
      ],
      Row(
        children: <Widget>[
          Expanded(
            child: UnderlineSelect(
              label: 'Start Date',
              value: _dateText(_start),
              onPressed: () => _pickDate(start: true),
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s16),
          Expanded(
            child: UnderlineSelect(
              label: 'End Date',
              value: _dateText(_end),
              onPressed: () => _pickDate(start: false),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      UnderlineSelect(
        label: 'Start Time',
        value: AppTimeSheet.formatTime(
          TimeOfDay(hour: _start.hour, minute: _start.minute),
        ),
        onPressed: _pickTime,
      ),
      if (priced) ...<Widget>[
        const SizedBox(height: AppSpaceTokens.s24),
        EstimatePanel(
          currency: _currency,
          budgetMinor: below ? 0 : (minor ?? 0),
          estimate: below ? null : _estimate,
          loading: _estimating && !below,
        ),
      ],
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
    final image = _story
        ? (_mediaPath == null ? null : seedMediaImage(_mediaPath!))
        : (_post != null && _post!.media.isNotEmpty
              ? seedMediaImage(_post!.media.first.url)
              : (_editing?.mediaUrl == null
                    ? null
                    : seedMediaImage(_editing!.mediaUrl!)));
    final startTime = AppTimeSheet.formatTime(
      TimeOfDay(hour: _start.hour, minute: _start.minute),
    );
    final tags = _audience.kind == AdAudience.interests
        ? _audience.styleTags.join(', ')
        : '';
    final countryName = _countryName ?? _everywhere;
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
      AdSummaryRow(label: 'Audience', value: audience),
      AdSummaryRow(
        label: 'Dates',
        value: '${_start.day} to ${_dateText(_end)}, $startTime',
      ),
      AdSummaryRow(
        label: 'Budget',
        value: formatMoney(minor, currency: _currency),
      ),
      AdSummaryRow(
        label: vatLabel(vat),
        value: formatMoney(vat.amountMinor, currency: _currency),
      ),
      AdSummaryRow(
        label: 'Total',
        emphasis: true,
        value: formatMoney(minor + vat.amountMinor, currency: _currency),
      ),
      if (vatReasonLine(vat) != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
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
          padding: const EdgeInsets.only(top: 12),
          child: AppBanner(message: _error!, tone: BannerTone.error),
        ),
    ];
  }
}
