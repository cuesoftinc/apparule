import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/receipt_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Ad Receipts: one row per payment, newest first, filtered by currency.
/// Tapping a row opens its receipt with the budget, VAT (C67) and total.
/// States: Loading, Empty, Error.
class AdReceiptsScreen extends ConsumerStatefulWidget {
  const AdReceiptsScreen({super.key});

  @override
  ConsumerState<AdReceiptsScreen> createState() => _AdReceiptsScreenState();
}

class _AdReceiptsScreenState extends ConsumerState<AdReceiptsScreen> {
  String? _currency;

  /// The receipt open beside the list on an iPad window (C84); null opens
  /// the newest shown.
  Receipt? _open;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adsReceiptsProvider);
    return YouInset(
      child: AppScreen(
        title: context.l10n.copy055,
        onBack: () => context.canPop()
            ? context.pop()
            : const AdsManagerRoute().go(context),
        backLabel: context.l10n.screenBackLabel,
        body: switch (state) {
          AsyncValue(:final value?)
              when value.items.isEmpty && !value.hasMore =>
            const YouStatePicture(
              picture: YouStatePictures.looks,
              child: EmptyStateBody(kind: EmptyStateKind.adReceipts),
            ),
          AsyncValue(:final value?) => _list(context, value),
          AsyncError() => YouLoadFailed(
            picture: YouStatePictures.looks,
            message: context.l10n.copy056,
            retryLabel: context.l10n.screenRetry,
            onRetry: () => ref.invalidate(adsReceiptsProvider),
          ),
          _ => _loading(context),
        },
      ),
    );
  }

  /// The loading drawing: the list's bones, and on an iPad window the open
  /// receipt's beside them, as the loaded page lays them out.
  Widget _loading(BuildContext context) {
    final list = ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: const <Widget>[
        _ChipsSkeleton(),
        SizedBox(height: AppSpaceTokens.s8),
        _ReceiptRowSkeleton(),
        _ReceiptRowSkeleton(),
        _ReceiptRowSkeleton(),
        _ReceiptRowSkeleton(),
        _ReceiptRowSkeleton(),
      ],
    );
    if (!isYouWide(context)) return list;
    return _panes(
      context,
      list: list,
      detail: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpaceTokens.s24,
          AppSpaceTokens.s8,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
        children: const <Widget>[
          Skeleton.bone(height: 24, width: 200),
          SizedBox(height: AppSpaceTokens.s16),
          Skeleton.bone(height: 20),
          SizedBox(height: AppSpaceTokens.s12),
          Skeleton.bone(height: 20),
          SizedBox(height: AppSpaceTokens.s12),
          Skeleton.bone(height: 20),
          SizedBox(height: AppSpaceTokens.s24),
          Skeleton.bone(height: 44),
        ],
      ),
    );
  }

  /// The list beside the open receipt on an iPad window (C84).
  Widget _panes(
    BuildContext context, {
    required Widget list,
    required Widget detail,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final listWidth = (constraints.maxWidth * 0.42).clamp(300.0, 420.0);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(width: listWidth, child: list),
          const AppDivider(vertical: true),
          Expanded(child: detail),
        ],
      );
    },
  );

  Widget _list(BuildContext context, PagedState<Receipt> page) {
    final all = page.items;
    final currencies = <String>{for (final r in all) r.currency}.toList();
    final shown = <Receipt>[
      for (final r in all)
        if (_currency == null || r.currency == _currency) r,
    ];
    final clash = currenciesClash(currencies);
    final wide = isYouWide(context);
    final open = shown.contains(_open)
        ? _open
        : (shown.isEmpty ? null : shown.first);
    final list = PagedChildrenView<Receipt>(
      state: page,
      skeleton: const _ReceiptRowSkeleton(),
      notifier: ref.read(adsReceiptsProvider.notifier),
      children: <Widget>[
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            children: <Widget>[
              AppChip(
                label: context.l10n.adsFilterAll,
                selected: _currency == null,
                onPressed: () => setState(() => _currency = null),
              ),
              for (final cur in currencies) ...<Widget>[
                const SizedBox(width: AppSpaceTokens.s8),
                AppChip(
                  label: currencySymbol(cur, disambiguate: clash),
                  selected: _currency == cur,
                  onPressed: () => setState(() => _currency = cur),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        for (final r in shown)
          _selected(
            context,
            selected: wide && r == open,
            child: ReceiptRow(
              title: r.title,
              date: _dateLine(r),
              amount: formatMoney(
                r.totalMinor,
                currency: r.currency,
                disambiguate: clash,
              ),
              onPressed: wide
                  ? () => setState(() => _open = r)
                  : () => showAdReceiptSheet(context, r),
            ),
          ),
      ],
    );
    if (!wide) return list;
    // An iPad window (C84): the list beside the open receipt, as Ads
    // Manager sits beside Campaign Detail; the amounts stay by their names.
    return _panes(
      context,
      list: list,
      detail: open == null
          ? const SizedBox.shrink()
          : SingleChildScrollView(
              key: ValueKey<String>(_receiptKey(open)),
              padding: appScrollPadding(
                context,
                const EdgeInsetsDirectional.fromSTEB(
                  AppSpaceTokens.s24,
                  AppSpaceTokens.s8,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s24,
                ),
              ),
              child: _ReceiptBody(receipt: open),
            ),
    );
  }

  /// The open receipt's row on the Raised fill, the list-detail selection.
  Widget _selected(
    BuildContext context, {
    required bool selected,
    required Widget child,
  }) => selected
      ? DecoratedBox(
          decoration: BoxDecoration(
            color: context.appColors.bgRaised,
            borderRadius: BorderRadius.circular(context.appRadii.md),
          ),
          child: child,
        )
      : child;
}

/// The currency chips' row (40 px, the 20 margin) before it loads.
class _ChipsSkeleton extends StatelessWidget {
  const _ChipsSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 40,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
        child: Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[_ChipBone(), _ChipBone()],
        ),
      ),
    );
  }
}

class _ChipBone extends StatelessWidget {
  const _ChipBone();

  @override
  Widget build(BuildContext context) => Skeleton.block(
    width: 56,
    height: 40,
    radius: context.appRadii.pill,
  );
}

/// One [ReceiptRow] before it loads: its 64 px row, 16 side padding, the 40
/// px disc, a title and a date line, and the amount.
class _ReceiptRowSkeleton extends StatelessWidget {
  const _ReceiptRowSkeleton();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 64),
    child: const Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s8,
      ),
      child: Row(
        children: <Widget>[
          Skeleton.block(width: 40, height: 40, round: true),
          SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(width: 160, height: 14),
                Skeleton.block(width: 100, height: 12),
              ],
            ),
          ),
          Skeleton.block(width: 64, height: 16),
        ],
      ),
    ),
  );
}

String _receiptKey(Receipt r) => r.number ?? '${r.title}-${r.paidAt}';

/// A receipt in a sheet: the budget, the VAT line with its reason (C67), the
/// total, the receipt number and date, and the PDF when there is one.
Future<void> showAdReceiptSheet(BuildContext context, Receipt r) =>
    Sheet.show<void>(
      context,
      title: context.l10n.copy057,
      child: _ReceiptBody(receipt: r),
    );

class _ReceiptBody extends StatelessWidget {
  const _ReceiptBody({required this.receipt});

  final Receipt receipt;

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final colors = context.appColors;
    final type = context.appType;
    final apple = r.provider == appleProvider;
    final credit = r.paidWithCredit;
    // The App Store collects any tax, and a payment credit made has none.
    final noVat = apple || credit;
    final reason = noVat ? null : vatReasonLine(r.vat);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(r.title, style: type.title.copyWith(color: colors.textPrimary)),
        const SizedBox(height: AppSpaceTokens.s4),
        Text(
          '${r.number ?? ''} · ${formatDayMonth(r.paidAt.toLocal())} '
          '${r.paidAt.toLocal().year}',
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppFlatRow.valueLine(
          title: context.l10n.copy040,
          value: formatMoney(r.budgetMinor, currency: r.currency),
        ),
        if (r.creditMinor > 0)
          AppFlatRow.valueLine(
            title: context.l10n.adsPromotionCredit,
            value: '−${formatMoney(r.creditMinor, currency: r.currency)}',
          ),
        // The App Store collects any tax: its receipts have no VAT line.
        if (!noVat)
          AppFlatRow.valueLine(
            title: vatLabel(context.l10n, r.vat),
            value: formatMoney(r.vat.amountMinor, currency: r.currency),
          ),
        if (reason != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              0,
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
            ),
            child: Text(
              reason,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        Row(
          children: <Widget>[
            Expanded(
              child: AppFlatRow.valueLine(
                title: context.l10n.ticketTotal,
                emphasis: true,
                value: formatMoney(r.totalMinor, currency: r.currency),
              ),
            ),
            if (r.pdfUrl != null)
              AppIconButton(
                icon: AppIcons.download,
                semanticLabel: context.l10n.copy058,
                onPressed: () => launchUrl(
                  Uri.parse(r.pdfUrl!),
                  mode: LaunchMode.externalApplication,
                ),
              ),
          ],
        ),
        if (apple || credit)
          AppFlatRow.valueLine(
            title: context.l10n.adsPaidVia,
            value: credit
                ? context.l10n.adsPaidWithCredit
                : context.l10n.adsPaidWithAppStore,
          ),
      ],
    );
  }
}

String _dateOf(Receipt r) {
  final at = r.paidAt.toLocal();
  return '${formatDayMonth(at)} ${at.year}';
}

/// `APR-AD-202612-00017` as the row shows it: `R-00017`.
String _shortNumber(String number) => 'R-${number.split('-').last}';

String _dateLine(Receipt r) =>
    '${_dateOf(r)}${r.number == null ? '' : ' · ${_shortNumber(r.number!)}'}';
