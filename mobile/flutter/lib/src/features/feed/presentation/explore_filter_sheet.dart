import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/feed/presentation/explore_filters.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the Discover filter sheet over [current]; resolves the filters the
/// viewer applied, or null when the sheet was dismissed. The price row
/// offers the currencies the API's [rates] price, starting on the
/// [viewerCurrency]; with no rates yet it is left out.
Future<ExploreFilters?> showExploreFilterSheet(
  BuildContext context, {
  required ExploreFilters current,
  required List<String> cities,
  required FxTable? rates,
  required String? viewerCurrency,
}) => Sheet.show<ExploreFilters>(
  context,
  title: context.l10n.discoverFilterTitle,
  child: _FilterSheet(
    initial: current,
    cities: cities,
    rates: rates,
    viewerCurrency: viewerCurrency,
  ),
);

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.initial,
    required this.cities,
    required this.rates,
    required this.viewerCurrency,
  });

  final ExploreFilters initial;
  final List<String> cities;
  final FxTable? rates;
  final String? viewerCurrency;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final List<String> _currencies = priceCurrencies(
    widget.rates,
    widget.viewerCurrency,
  );
  late ExploreFilters _filters =
      widget.initial.currency == null && _currencies.isNotEmpty
      ? widget.initial.copyWith(currency: _currencies.first)
      : widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final currency = _filters.currency;
    final edges = currency == null ? null : bandEdges(currency, widget.rates);
    String money(int minor) => formatMoney(minor, currency: currency!);

    Widget section(String title, Widget body) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: type.bodyStrong.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          body,
        ],
      ),
    );

    Widget chips(List<Widget> children) => Wrap(
      spacing: AppSpaceTokens.s8,
      runSpacing: AppSpaceTokens.s8,
      children: children,
    );

    // A long set of chips is one row that scrolls sideways, never a ragged
    // second row.
    Widget chipRow(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(spacing: AppSpaceTokens.s8, children: children),
    );

    final categoryLabels = <ExploreCategory, String>{
      ExploreCategory.women: l10n.discoverChipWomen,
      ExploreCategory.men: l10n.discoverChipMen,
      ExploreCategory.ankara: l10n.discoverChipAnkara,
      ExploreCategory.asoOke: l10n.discoverChipAsoOke,
      ExploreCategory.lagos: l10n.discoverChipLagos,
    };
    final sortLabels = <ExploreSort, String>{
      ExploreSort.bestMatch: l10n.discoverSortBestMatch,
      ExploreSort.newest: l10n.discoverSortNewest,
      ExploreSort.mostLiked: l10n.discoverSortMostLiked,
      ExploreSort.priceLow: l10n.discoverSortPriceLow,
      ExploreSort.priceHigh: l10n.discoverSortPriceHigh,
    };
    final bandLabels = <PriceBand, String>{
      if (edges != null) ...<PriceBand, String>{
        PriceBand.budget: l10n.discoverFilterPriceBudget(money(edges.$1)),
        PriceBand.mid: l10n.discoverFilterPriceMid(
          money(edges.$1),
          money(edges.$2),
        ),
        PriceBand.premium: l10n.discoverFilterPricePremium(money(edges.$2)),
      },
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s20),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.discoverFilterFitsYou,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s2),
                    Text(
                      l10n.discoverFilterFitsYouBody,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              AppSwitch(
                value: _filters.fitsYou,
                semanticLabel: l10n.discoverFilterFitsYou,
                onChanged: (value) => setState(
                  () => _filters = _filters.copyWith(fitsYou: value),
                ),
              ),
            ],
          ),
        ),
        section(
          l10n.discoverFilterCategory,
          chips(<Widget>[
            for (final entry in categoryLabels.entries)
              AppChip(
                label: entry.value,
                selected: _filters.category == entry.key,
                onPressed: () => setState(
                  () => _filters = _filters.copyWith(
                    category: () =>
                        _filters.category == entry.key ? null : entry.key,
                  ),
                ),
              ),
          ]),
        ),
        if (bandLabels.isNotEmpty)
          section(
            l10n.discoverFilterPrice,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                chipRow(<Widget>[
                  for (final code in _currencies)
                    AppChip(
                      label: currencySymbol(code),
                      selected: currency == code,
                      onPressed: () => setState(
                        () => _filters = _filters.copyWith(currency: code),
                      ),
                    ),
                ]),
                const SizedBox(height: AppSpaceTokens.s12),
                chips(<Widget>[
                  for (final entry in bandLabels.entries)
                    AppChip(
                      label: entry.value,
                      selected: _filters.band == entry.key,
                      onPressed: () => setState(
                        () => _filters = _filters.copyWith(
                          band: () =>
                              _filters.band == entry.key ? null : entry.key,
                        ),
                      ),
                    ),
                ]),
              ],
            ),
          ),
        if (widget.cities.isNotEmpty)
          section(
            l10n.discoverFilterCity,
            chips(<Widget>[
              for (final city in widget.cities)
                AppChip(
                  label: city,
                  selected: _filters.city == city,
                  onPressed: () => setState(
                    () => _filters = _filters.copyWith(
                      city: () => _filters.city == city ? null : city,
                    ),
                  ),
                ),
            ]),
          ),
        section(
          l10n.discoverFilterSort,
          chipRow(<Widget>[
            for (final entry in sortLabels.entries)
              AppChip(
                label: entry.value,
                selected: _filters.sort == entry.key,
                onPressed: () => setState(
                  () => _filters = _filters.copyWith(sort: entry.key),
                ),
              ),
          ]),
        ),
        Button(
          label: l10n.discoverFilterApply,
          expand: true,
          onPressed: () => Navigator.of(context).pop(_filters),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Button(
          label: l10n.discoverFilterReset,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => setState(
            () => _filters = ExploreFilters(currency: _currencies.firstOrNull),
          ),
        ),
      ],
    );
  }
}
