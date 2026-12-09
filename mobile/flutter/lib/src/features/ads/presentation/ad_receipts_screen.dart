import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/receipt_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ads_parts.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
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
        title: 'Ad Receipts',
        onBack: () => context.canPop()
            ? context.pop()
            : const AdsManagerRoute().go(context),
        backLabel: AdsText.back,
        body: switch (state) {
          AsyncData(:final value) when value.isEmpty => const YouStatePicture(
            picture: YouStatePictures.looks,
            child: EmptyStateBody(kind: EmptyStateKind.adReceipts),
          ),
          AsyncData(:final value) => _list(context, value),
          AsyncError() => YouLoadFailed(
            picture: YouStatePictures.looks,
            message: 'Could not load your receipts',
            retryLabel: AdsText.retry,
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
        const EdgeInsets.fromLTRB(20, 12, 20, 24),
      ),
      children: const <Widget>[
        AppBone(height: 32, width: 240),
        SizedBox(height: AppSpaceTokens.s16),
        AppBone(height: 48),
        SizedBox(height: AppSpaceTokens.s8),
        AppBone(height: 48),
        SizedBox(height: AppSpaceTokens.s8),
        AppBone(height: 48),
      ],
    );
    if (!_hasPanes(context)) return list;
    return _panes(
      context,
      list: list,
      detail: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s24,
          AppSpaceTokens.s8,
          AppSpaceTokens.s16,
          AppSpaceTokens.s24,
        ),
        children: const <Widget>[
          AppBone(height: 24, width: 200),
          SizedBox(height: AppSpaceTokens.s16),
          AppBone(height: 20),
          SizedBox(height: AppSpaceTokens.s12),
          AppBone(height: 20),
          SizedBox(height: AppSpaceTokens.s12),
          AppBone(height: 20),
          SizedBox(height: AppSpaceTokens.s24),
          AppBone(height: 44),
        ],
      ),
    );
  }

  /// Two panes only in an expanded window (840 and up), where the receipt
  /// is meaningful beside the list; a medium window keeps one list that
  /// opens the receipt in a sheet.
  bool _hasPanes(BuildContext context) => context.windowClass.isExpanded;

  /// The list beside the open receipt on an expanded window (C84).
  Widget _panes(
    BuildContext context, {
    required Widget list,
    required Widget detail,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final listWidth = (constraints.maxWidth * 0.42).clamp(300.0, 420.0);
      final colors = context.appColors;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(width: listWidth, child: list),
          ColoredBox(
            color: colors.lineHairline,
            child: const SizedBox(width: 1),
          ),
          Expanded(child: detail),
        ],
      );
    },
  );

  Widget _list(BuildContext context, List<Receipt> all) {
    final currencies = <String>{for (final r in all) r.currency}.toList();
    final shown = <Receipt>[
      for (final r in all)
        if (_currency == null || r.currency == _currency) r,
    ];
    final clash = currenciesClash(currencies);
    final wide = _hasPanes(context);
    final open = shown.contains(_open)
        ? _open
        : (shown.isEmpty ? null : shown.first);
    final list = ListView(
      padding: appScrollPadding(context, const EdgeInsets.only(bottom: 24)),
      children: <Widget>[
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: <Widget>[
              AppChip(
                label: AdsText.filterAll,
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
                const EdgeInsets.fromLTRB(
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

String _receiptKey(Receipt r) => r.number ?? '${r.title}-${r.paidAt}';

/// A receipt in a sheet: the budget, the VAT line with its reason (C67), the
/// total, the receipt number and date, and the PDF when there is one.
Future<void> showAdReceiptSheet(BuildContext context, Receipt r) =>
    Sheet.show<void>(
      context,
      title: 'Receipt',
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
    final reason = vatReasonLine(r.vat);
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
        AdSummaryRow(
          label: 'Ad Budget',
          value: formatMoney(r.amountMinor, currency: r.currency),
        ),
        AdSummaryRow(
          label: vatLabel(r.vat),
          value: formatMoney(r.vat.amountMinor, currency: r.currency),
        ),
        if (reason != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              reason,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ),
        AdSummaryRow(
          label: 'Total',
          emphasis: true,
          value: formatMoney(r.totalMinor, currency: r.currency),
        ),
        if (r.pdfUrl != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s12),
          Button(
            label: 'Open PDF',
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: () => launchUrl(
              Uri.parse(r.pdfUrl!),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ],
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
