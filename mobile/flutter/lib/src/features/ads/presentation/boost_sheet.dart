import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_slider.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/currency_picker.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:apparule/src/features/ads/presentation/iap_tier_picker.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Boost Sheet (Figma 547:49175): boost the post [postId] from the own post
/// menu. A budget on a slider between the rate card minimum and four times
/// it, 3, 7 or 14 days, the estimate with VAT on top (C67), and Boost for
/// the total. It makes the campaign, sends it for review and goes on to
/// payment (approved) or to the review screen. States: Loading (the
/// estimate), Error, and No Access (not a designer, or under 18).
///
/// On an iPad window it is a whole-screen page instead of a card over the
/// profile (C84): the post's picture beside the boost in landscape and
/// across the top in portrait, the controls beside the estimate.
Future<void> showBoostSheet(BuildContext context, {required String postId}) {
  // Without the ad checks no campaign can be submitted, and a store build
  // that may not sell promotion never opens it: say so, load nothing.
  // Boosting makes an ad, so it waits for this session's answer like the Ads
  // Manager's New Campaign.
  if (!context.windowClass.isCompact) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CapabilityGate(
          capability: Capability.adsMedia,
          create: true,
          child: CapabilityGate(
            capability: Capability.buyPromotion,
            child: _BoostBody(postId: postId, outer: context, wide: true),
          ),
        ),
      ),
    );
  }
  return Sheet.show<void>(
    context,
    title: context.l10n.copy053,
    child: CapabilityGate(
      capability: Capability.adsMedia,
      surface: CapabilitySurface.sheet,
      create: true,
      child: CapabilityGate(
        capability: Capability.buyPromotion,
        surface: CapabilitySurface.sheet,
        child: _BoostBody(postId: postId, outer: context),
      ),
    ),
  );
}

class _BoostBody extends ConsumerStatefulWidget {
  const _BoostBody({
    required this.postId,
    required this.outer,
    this.wide = false,
  });

  final String postId;
  final BuildContext outer;

  /// The iPad page rather than the phone sheet.
  final bool wide;

  @override
  ConsumerState<_BoostBody> createState() => _BoostBodyState();
}

class _BoostBodyState extends ConsumerState<_BoostBody> {
  static const List<int> _days = <int>[3, 7, 14];

  double? _budget;
  int _dayChoice = 1;
  Estimate? _estimate;
  bool _estimating = false;
  bool _sending = false;
  Object? _error;
  Timer? _debounce;
  Post? _post;
  RateCard? _card;
  bool _noAccess = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final post = await ref.read(postRepositoryProvider).post(widget.postId);
      final card = await _rateCard(post.currency);
      // An account that cannot advertise is refused here, not at Boost.
      await ref.read(adsRepositoryProvider).campaigns();
      // On iOS the budget is one of the App Store's tiers, priced by the store.
      var offers = const <IapOffer>[];
      if (ref.read(iapActiveProvider)) {
        try {
          offers = (await ref.read(iapOffersProvider.future)).offers;
        } on Object {
          // The sheet then says the App Store is unavailable.
        }
      }
      if (!mounted) return;
      setState(() {
        _post = post;
        _card = card;
        // No currency of the advertiser's own: they choose one first.
        _budget = card.currency.isEmpty
            ? null
            : (offers.isEmpty
                  ? (card.minimumMinor * 2).toDouble()
                  : _nearestTier(offers, card.minimumMinor * 2));
      });
      if (card.currency.isNotEmpty) await _estimateNow();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _noAccess = isNoAccess(error);
      });
    }
  }

  /// The tier whose budget is closest to [wanted].
  static double _nearestTier(List<IapOffer> offers, int wanted) {
    final sorted = <IapOffer>[...offers]
      ..sort(
        (a, b) => (a.budgetMinor - wanted).abs().compareTo(
          (b.budgetMinor - wanted).abs(),
        ),
      );
    return sorted.first.budgetMinor.toDouble();
  }

  /// The rate card in the post's currency, or the advertiser's own when ads
  /// are not priced in the post's.
  Future<RateCard> _rateCard(String? currency) async {
    final repo = ref.read(adsRepositoryProvider);
    final region = ref.read(deviceRegionProvider);
    try {
      return await repo.rateCard(currency: currency, region: region);
    } on Object catch (error) {
      final unsupported =
          error is ApiFailure && error.code == 'currency_unsupported';
      if (currency == null || !unsupported) rethrow;
      return repo.rateCard(region: region);
    }
  }

  Future<void> _chooseCurrency(String currency) async {
    setState(() => _error = null);
    try {
      final card = await ref
          .read(adsRepositoryProvider)
          .rateCard(currency: currency);
      if (!mounted) return;
      setState(() {
        _card = card;
        _budget = (card.minimumMinor * 2).toDouble();
      });
      await _estimateNow();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _changed() {
    _debounce?.cancel();
    setState(() => _estimating = true);
    _debounce = Timer(const Duration(milliseconds: 300), _estimateNow);
  }

  Future<void> _estimateNow() async {
    final card = _card;
    final budget = _budget;
    if (card == null || budget == null) return;
    setState(() => _estimating = true);
    try {
      final e = await ref
          .read(adsRepositoryProvider)
          .estimate(
            budgetMinor: budget.round(),
            currency: card.currency,
            days: _days[_dayChoice],
            placements: const <AdPlacement>[AdPlacement.feed],
          );
      if (!mounted) return;
      setState(() {
        _estimate = e;
        _estimating = false;
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _estimating = false;
          _error = error;
        });
      }
    }
  }

  Future<void> _boost() async {
    final card = _card;
    final post = _post;
    final budget = _budget;
    if (card == null || post == null || budget == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final start = DateTime.now().add(const Duration(minutes: 70));
    try {
      final campaign = await ref
          .read(adsRepositoryProvider)
          .create(
            AdDraft(
              name: _name(post),
              placements: const <AdPlacement>[AdPlacement.feed],
              // The account's own country, or everywhere when it has none.
              audience: AudienceDraft(
                country: ref.read(accountCountryProvider),
              ),
              currency: card.currency,
              budgetMinor: budget.round(),
              startsAt: start,
              endsAt: start.add(Duration(days: _days[_dayChoice])),
              postId: post.id,
            ),
          );
      ref.invalidate(adsCampaignsProvider);
      if (!mounted) return;
      final outer = widget.outer;
      Navigator.of(context).pop();
      if (!outer.mounted) return;
      if (campaign.status == CampaignStatus.approved) {
        unawaited(AdPaymentRoute(id: campaign.id).push<void>(outer));
      } else {
        unawaited(CampaignReviewRoute(id: campaign.id).push<void>(outer));
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = error;
      });
    }
  }

  String _name(Post post) {
    final caption = post.caption.trim();
    final text = caption.isEmpty ? context.l10n.adsBoostedPost : caption;
    return text.length <= 80 ? text : text.substring(0, 80);
  }

  /// The iPad page: the post's picture as the media of the page, [parts]
  /// laid out at the page's width and [actions] at the end.
  Widget _page(
    BuildContext context, {
    required List<Widget> parts,
    List<Widget> actions = const <Widget>[],
  }) {
    final media = _post?.media;
    return YouMediaScaffold(
      // The boost is a few short controls: in portrait the post's picture
      // takes the room they leave, so no blank band sits above Boost.
      portraitMediaShare: 0.66,
      media: YouCoverImage(
        image: media == null || media.isEmpty
            ? null
            : seedMediaImage(
                media.first.url,
                width: ImageWidth.card,
                rungs: media.first.rungs,
              ),
      ),
      child: AppScreen(
        title: context.l10n.copy053,
        onBack: () => Navigator.of(context).pop(),
        backLabel: context.l10n.screenBackLabel,
        actionPlacement: AppActionPlacement.endOfContent,
        actions: youActions(context, actions),
        body: Builder(
          builder: (context) => SingleChildScrollView(
            padding: appScrollPadding(
              context,
              const EdgeInsets.only(top: AppSpaceTokens.s8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: parts,
                  ),
                ),
                const AppScreenTail(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    if (_noAccess) {
      final parts = <Widget>[
        Text(
          context.l10n.adsNoAccessTitle,
          style: type.title.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Text(
          context.l10n.adsNoAccessBody,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
      ];
      final become = Button(
        label: context.l10n.adsBecomeDesigner,
        expand: true,
        onPressed: () {
          final outer = widget.outer;
          Navigator.of(context).pop();
          if (outer.mounted) {
            unawaited(const DesignerOnboardingRoute().push<void>(outer));
          }
        },
      );
      if (widget.wide) {
        return _page(context, parts: parts, actions: <Widget>[become]);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ...parts,
          const SizedBox(height: AppSpaceTokens.s16),
          become,
        ],
      );
    }
    final post = _post;
    final card = _card;
    final budget = _budget;
    if (post != null && card != null && card.currency.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            context.l10n.adsChooseCurrency,
            style: type.label.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          CurrencyPicker(
            selected: '',
            options: adCurrencyChoices(context.l10n, card),
            onChanged: (c) => unawaited(_chooseCurrency(c)),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              context.l10n.adsCurrencyLoadFailed,
              style: type.caption.copyWith(color: colors.stateDanger),
            ),
          ],
        ],
      );
    }
    if (post == null || card == null || budget == null) {
      if (_error != null) {
        final title = Text(
          context.l10n.adsBoostLoadFailed,
          style: type.title.copyWith(color: colors.textPrimary),
        );
        final retry = Button(
          label: context.l10n.screenRetry,
          expand: true,
          onPressed: () {
            setState(() => _error = null);
            unawaited(_load());
          },
        );
        if (widget.wide) {
          return _page(
            context,
            parts: <Widget>[title],
            actions: <Widget>[retry],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            title,
            const SizedBox(height: AppSpaceTokens.s16),
            retry,
          ],
        );
      }
      if (widget.wide) {
        return _page(context, parts: const <Widget>[_BoostLoading()]);
      }
      return const _BoostLoading();
    }
    final cur = card.currency;
    final apple = ref.watch(iapActiveProvider);
    final offers = apple
        ? (ref.watch(iapOffersProvider).value?.offers ?? const <IapOffer>[])
        : const <IapOffer>[];
    final split = creditSplitFor(
      ref,
      currency: cur,
      budgetMinor: budget.round(),
      vatRateBps: _estimate?.vat.rateBps ?? 0,
      apple: apple,
    );
    // Credit that pays a tier whole needs no store price.
    final price = apple && !split.used
        ? offers
              .where((o) => o.budgetMinor == budget.round())
              .firstOrNull
              ?.price
        : null;
    // The App Store collects any tax on iOS: no VAT line, and its own price.
    final vat = apple ? AdVat.none : (_estimate?.vat ?? AdVat.none);
    final total = split.used
        ? split.cash + (apple ? 0 : split.vatMinor)
        : budget.round() + vat.amountMinor;
    final max = (card.minimumMinor * 4).toDouble();
    final controls = <Widget>[
      Row(
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(context.appRadii.md),
              color: colors.bgRaised,
            ),
            child: post.media.isEmpty
                ? null
                : Image(
                    image: seedMediaImage(
                      post.media.first.url,
                      width: ImageWidth.thumb,
                      rungs: post.media.first.rungs,
                    ),
                    fit: BoxFit.cover,
                  ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  post.caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.label.copyWith(color: colors.textPrimary),
                ),
                Text(
                  context.l10n.adsPostStats(
                    formatCount(post.likeCount),
                    formatCount(post.commentCount),
                  ),
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      if (apple) ...<Widget>[
        Text(
          context.l10n.copy032,
          style: type.label.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        if (offers.isEmpty)
          Text(
            context.l10n.adsIapUnavailable,
            style: type.caption.copyWith(color: colors.stateDanger),
          )
        else
          IapTierPicker(
            offers: offers,
            budgetMinor: budget.round(),
            enabled: !_sending,
            onChanged: (o) {
              setState(() => _budget = o.budgetMinor.toDouble());
              _changed();
            },
          ),
      ] else ...<Widget>[
        Row(
          children: <Widget>[
            Text(
              context.l10n.copy032,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
            const Spacer(),
            Text(
              formatMoney(budget.round(), currency: cur),
              style: type.label.copyWith(
                color: colors.textPrimary,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        AppSlider(
          value: budget,
          min: card.minimumMinor.toDouble(),
          max: max,
          divisions: 12,
          semanticLabel: context.l10n.copy054,
          labelFor: (v) => formatMoney(v.round(), currency: cur),
          onChanged: _sending
              ? null
              : (v) {
                  setState(() => _budget = v);
                  _changed();
                },
        ),
        Row(
          children: <Widget>[
            Text(
              context.l10n.adsMinAmount(
                formatMoney(card.minimumMinor, currency: cur),
              ),
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
            const Spacer(),
            Text(
              context.l10n.adsMaxAmount(
                formatMoney(max.round(), currency: cur),
              ),
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ],
      const SizedBox(height: AppSpaceTokens.s12),
      Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          for (var i = 0; i < _days.length; i++)
            AppChip(
              label: context.l10n.adsDaysChoice('${_days[i]}'),
              selected: i == _dayChoice,
              onPressed: _sending
                  ? null
                  : () {
                      setState(() => _dayChoice = i);
                      _changed();
                    },
            ),
        ],
      ),
    ];
    final estimate = <Widget>[
      EstimatePanel(
        currency: cur,
        budgetMinor: budget.round(),
        estimate: _estimate,
        loading: _estimating && _estimate == null,
        price: price,
        credit: split,
      ),
      AdCreditNote(
        currency: cur,
        budgetMinor: budget.round(),
        vatRateBps: _estimate?.vat.rateBps ?? 0,
      ),
      if (_error != null) ...<Widget>[
        const SizedBox(height: AppSpaceTokens.s8),
        Text(
          context.l10n.adsBoostFailed,
          style: type.caption.copyWith(color: colors.stateDanger),
        ),
      ],
    ];
    final boost = Button(
      label: split.covers
          ? context.l10n.adsBoostWithCredit
          : context.l10n.adsBoostFor(
              price ?? formatMoney(total, currency: cur),
            ),
      expand: true,
      loading: _sending,
      onPressed:
          _sending || _estimating || (apple && !split.used && price == null)
          ? null
          : _boost,
    );
    if (widget.wide) {
      // The budget and dates beside the estimate where both fit.
      return _page(
        context,
        parts: <Widget>[
          YouColumns(
            minColumn: 280,
            maxColumns: 2,
            gap: AppSpaceTokens.s32,
            runGap: AppSpaceTokens.s16,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: controls,
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: estimate,
              ),
            ],
          ),
        ],
        actions: <Widget>[boost],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ...controls,
        const SizedBox(height: AppSpaceTokens.s16),
        ...estimate,
        const SizedBox(height: AppSpaceTokens.s16),
        boost,
      ],
    );
  }
}

/// Loading: the post row, budget, slider, days, estimate and button as
/// blocks, in the loaded layout's order.
class _BoostLoading extends StatelessWidget {
  const _BoostLoading();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Skeleton.block(width: 56, height: 56, radius: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Skeleton.block(width: 160, height: 12),
                  Skeleton.block(width: 100, height: 12),
                ],
              ),
            ),
          ],
        ),
        Skeleton.block(width: 120, height: 12),
        Skeleton.block(width: double.infinity, height: 24, radius: 12),
        Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Skeleton.block(width: 72, height: 32, radius: 16),
            Skeleton.block(width: 72, height: 32, radius: 16),
            Skeleton.block(width: 72, height: 32, radius: 16),
          ],
        ),
        Skeleton.block(width: double.infinity, height: 96, radius: 12),
        Skeleton.block(width: double.infinity, height: 44, radius: 12),
      ],
    );
  }
}
