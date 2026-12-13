import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:apparule/src/features/orders/presentation/country_field.dart';
import 'package:apparule/src/features/profile/presentation/own_country.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

String shippingStatusLabel(BuildContext context, ShipmentStatus status) {
  final l10n = context.l10n;
  return switch (status) {
    ShipmentStatus.inTransit => l10n.trackingInTransit,
    ShipmentStatus.outForDelivery => l10n.trackingOutForDelivery,
    ShipmentStatus.delivered => l10n.trackingDelivered,
    ShipmentStatus.exception => l10n.trackingException,
    ShipmentStatus.returned => l10n.trackingReturned,
    ShipmentStatus.quoted ||
    ShipmentStatus.selected ||
    ShipmentStatus.labelCreated => l10n.trackingLabelCreated,
  };
}

/// The carrier's story of one parcel (R48): newest step current, earlier
/// steps done, the label first. Shown in the order thread and detail once a
/// label exists.
class TrackingTimeline extends StatelessWidget {
  const TrackingTimeline({required this.shipping, this.open, super.key});

  final OrderShipping shipping;

  /// Opens the carrier's tracking page; the system browser when null.
  final Future<bool> Function(Uri url)? open;

  @override
  Widget build(BuildContext context) {
    final number = shipping.trackingNumber;
    if (number == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final events = shipping.events.reversed.toList();
    final delivered = shipping.status == ShipmentStatus.delivered;

    Widget row({
      required TimelineDotState dot,
      required String label,
      required String? meta,
      required bool last,
    }) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TimelineConnector(state: dot, last: last),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: last ? 0 : AppLayoutTokens.blockGap,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style:
                          (dot == TimelineDotState.current
                                  ? context.appType.bodyStrong
                                  : context.appType.body)
                              .copyWith(color: context.appColors.textPrimary),
                    ),
                    if (meta != null) ...<Widget>[
                      const SizedBox(height: AppSpaceTokens.s2),
                      Text(
                        meta,
                        style: context.appType.caption.copyWith(
                          color: context.appColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      key: const ValueKey<String>('tracking-timeline'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
          child: Text(
            l10n.trackingLine(shipping.carrier ?? '', number),
            style: context.appType.caption.copyWith(
              color: context.appColors.textSecondary,
            ),
          ),
        ),
        if (shipping.trackingUrl case final url? when url.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Button(
                key: const ValueKey<String>('tracking-carrier-link'),
                label: l10n.trackingCarrierLink,
                kind: ButtonKind.ghost,
                size: ButtonSize.sm,
                onPressed: () => unawaited(_openLink(open, url)),
              ),
            ),
          ),
        for (final (index, event) in events.indexed)
          row(
            dot: index == 0 && !delivered
                ? TimelineDotState.current
                : TimelineDotState.done,
            label: event.location.isEmpty
                ? shippingStatusLabel(context, event.status)
                : l10n.trackingEvent(
                    shippingStatusLabel(context, event.status),
                    event.location,
                  ),
            meta: formatDateClock(event.occurredAt),
            last: false,
          ),
        row(
          dot: events.isEmpty
              ? TimelineDotState.current
              : TimelineDotState.done,
          label: l10n.trackingLabelCreated,
          meta: null,
          last: true,
        ),
      ],
    );
  }
}

Future<bool> _openExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

Future<bool> _openLink(Future<bool> Function(Uri url)? open, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return false;
  return (open ?? _openExternal)(uri);
}

/// The designer's shipping documents (R123): the label the carrier issued and,
/// where it returns one, the commercial invoice. Each opens from a link the
/// API signs; the shopper never gets them.
class ShippingDocuments extends StatelessWidget {
  const ShippingDocuments({required this.shipping, this.open, super.key});

  final OrderShipping shipping;

  /// Opens a document; the system browser when null.
  final Future<bool> Function(Uri url)? open;

  @override
  Widget build(BuildContext context) {
    final label = shipping.labelUrl;
    if (label == null || label.isEmpty) return const SizedBox.shrink();
    final invoice = shipping.invoiceUrl;
    final l10n = context.l10n;
    final format = shipping.labelFormat;
    return Column(
      key: const ValueKey<String>('shipping-documents'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: AppSectionLabel(l10n.shippingLabelHeading)),
            AppIconButton(
              key: const ValueKey<String>('label-download'),
              icon: AppIcons.download,
              semanticLabel: format == null || format.isEmpty
                  ? l10n.shippingLabelDownload
                  : '${l10n.shippingLabelDownload} · $format',
              onPressed: () => unawaited(_openLink(open, label)),
            ),
            if (invoice != null && invoice.isNotEmpty)
              AppIconButton(
                key: const ValueKey<String>('invoice-download'),
                icon: AppIcons.fileText,
                semanticLabel: l10n.shippingInvoiceDownload,
                onPressed: () => unawaited(_openLink(open, invoice)),
              ),
          ],
        ),
      ],
    );
  }
}

/// Loading layout of [TrackingTimeline]: the tracking line and four rows.
class TrackingTimelineSkeleton extends StatelessWidget {
  const TrackingTimelineSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey<String>('tracking-skeleton'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const AppBone(height: 14, width: 180),
        const SizedBox(height: AppSpaceTokens.s12),
        for (var i = 0; i < 4; i++) ...<Widget>[
          const Row(
            children: <Widget>[
              AppBone(height: 14, width: 14, circle: true),
              SizedBox(width: AppSpaceTokens.s12),
              Expanded(child: AppBone(height: 16)),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s16),
        ],
      ],
    );
  }
}

/// Shipping at checkout (R48): live carrier rates in the order's currency,
/// added to the designer's price and shown before the shopper pays, with the
/// duties note. Asks once when the quoted order opens; a deployment with no
/// carrier answers `shippingUnavailable` and the section steps aside.
class ShippingSection extends ConsumerStatefulWidget {
  const ShippingSection({
    required this.order,
    required this.onQuote,
    required this.onSelect,
    required this.onFixAddress,
    required this.onOff,
    super.key,
  });

  final Order order;
  final Future<void> Function() onQuote;
  final Future<void> Function(String rateId) onSelect;

  /// Opens the delivery address editor; resolves once saved.
  final Future<void> Function() onFixAddress;
  final VoidCallback onOff;

  @override
  ConsumerState<ShippingSection> createState() => _ShippingSectionState();
}

enum _Problem { pickup, address, again, noRates }

class _ShippingSectionState extends ConsumerState<ShippingSection> {
  bool _asking = false;
  _Problem? _problem;
  String? _addressMessage;
  String? _busyRate;

  @override
  void initState() {
    super.initState();
    if (widget.order.shipping == null || widget.order.shipping!.rates.isEmpty) {
      unawaited(_ask());
    }
  }

  Future<void> _ask() async {
    setState(() {
      _asking = true;
      _problem = null;
    });
    try {
      await widget.onQuote();
    } on OrderException catch (error) {
      if (!mounted) return;
      switch (error.code) {
        case OrderErrorCode.shippingUnavailable:
          widget.onOff();
        case OrderErrorCode.shipFromMissing:
          setState(() => _problem = _Problem.pickup);
        case OrderErrorCode.addressInvalid:
          setState(() {
            _problem = _Problem.address;
            _addressMessage = error.fields.values.join(' · ');
          });
        case OrderErrorCode.shippingFailed:
          setState(() => _problem = _Problem.noRates);
        case OrderErrorCode.shippingInvalid ||
            OrderErrorCode.duplicateRequest ||
            OrderErrorCode.snapshotInvalid ||
            OrderErrorCode.paymentFailed ||
            OrderErrorCode.networkFailed:
          setState(() => _problem = _Problem.again);
      }
    } on Object {
      if (mounted) setState(() => _problem = _Problem.again);
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  Future<void> _choose(String rateId) async {
    setState(() => _busyRate = rateId);
    try {
      await widget.onSelect(rateId);
    } finally {
      if (mounted) setState(() => _busyRate = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final order = widget.order;
    final shipping = order.shipping;
    final selected = shipping?.selected;

    return Column(
      key: const ValueKey<String>('shipping-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSectionLabel(l10n.shippingHeading),
        const SizedBox(height: AppSpaceTokens.s12),
        if (_asking)
          Semantics(
            label: l10n.shippingLoading,
            child: const _ShippingSkeleton(),
          )
        else if (_problem == _Problem.pickup)
          AppBanner(
            key: const ValueKey<String>('shipping-pickup-missing'),
            message:
                '${l10n.shippingPickupMissingTitle}. '
                '${l10n.shippingPickupMissingLine}',
            tone: BannerTone.warn,
          )
        else if (_problem == _Problem.address)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              AppBanner(
                key: const ValueKey<String>('shipping-address-problem'),
                message:
                    '${l10n.shippingAddressProblem}: ${_addressMessage ?? ''}',
                tone: BannerTone.error,
              ),
              Button(
                label: l10n.shippingEditAddress,
                kind: ButtonKind.secondary,
                expand: true,
                onPressed: () => unawaited(
                  widget.onFixAddress().then((_) {
                    if (mounted) return _ask();
                  }),
                ),
              ),
            ],
          )
        else if (_problem != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Text(
                _problem == _Problem.noRates
                    ? l10n.shippingNoRates
                    : l10n.shippingLoadFailed,
                style: context.appType.body.copyWith(
                  color: context.appColors.textSecondary,
                ),
              ),
              Button(
                label: l10n.shippingTryAgain,
                kind: ButtonKind.secondary,
                expand: true,
                onPressed: () => unawaited(_ask()),
              ),
            ],
          )
        else if (shipping != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayoutTokens.itemGap,
            children: <Widget>[
              for (final rate in shipping.rates)
                AppChoiceRow(
                  key: ValueKey<String>('shipping-rate-${rate.id}'),
                  title: rate.service,
                  detail: _rateDetail(context, rate),
                  selected: selected?.id == rate.id,
                  trailing: Text(
                    formatMoney(rate.amountCents, currency: rate.currency),
                    style: context.appType.bodyStrong.copyWith(
                      color: context.appColors.textPrimary,
                    ),
                  ),
                  onChanged: _busyRate == null
                      ? (_) => unawaited(_choose(rate.id))
                      : null,
                ),
              if (shipping.dutiesNote.isNotEmpty)
                Text(
                  shipping.dutiesNote,
                  key: const ValueKey<String>('duties-note'),
                  style: context.appType.caption.copyWith(
                    color: context.appColors.textSecondary,
                  ),
                ),
              if (selected == null)
                Text(
                  l10n.shippingChoose,
                  style: context.appType.caption.copyWith(
                    color: context.appColors.textSecondary,
                  ),
                )
              else
                _Totals(
                  design: order.quoteCents ?? 0,
                  shipping: selected.amountCents,
                  insurance: selected.insuranceCents,
                  insuredAt: selected.insuredCents,
                  currency: order.currency,
                ),
            ],
          ),
      ],
    );
  }
}

/// A rate's delivery time, carrier and the cost of insuring it.
String _rateDetail(BuildContext context, ShippingRate rate) {
  final l10n = context.l10n;
  // No delivery time from the carrier: its name alone, never "0-0 days".
  final eta = rate.etaMaxDays <= 0
      ? rate.carrier
      : l10n.shippingRateDetail(rate.etaMinDays, rate.etaMaxDays, rate.carrier);
  final cost = formatMoney(rate.insuranceCents, currency: rate.currency);
  return '$eta · ${l10n.shippingInsuredPlus(cost)}';
}

class _Totals extends StatelessWidget {
  const _Totals({
    required this.design,
    required this.shipping,
    required this.insurance,
    required this.insuredAt,
    required this.currency,
  });

  final int design;
  final int shipping;
  final int insurance;
  final int insuredAt;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget line(String label, int cents, {bool strong = false}) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: (strong ? context.appType.bodyStrong : context.appType.body)
              .copyWith(
                color: strong
                    ? context.appColors.textPrimary
                    : context.appColors.textSecondary,
              ),
        ),
        Text(
          formatMoney(cents, currency: currency),
          style: (strong ? context.appType.bodyStrong : context.appType.body)
              .copyWith(
                color: strong
                    ? context.appColors.textPrimary
                    : context.appColors.textSecondary,
              ),
        ),
      ],
    );
    return Column(
      key: const ValueKey<String>('shipping-total'),
      spacing: AppSpaceTokens.s4,
      children: <Widget>[
        line(l10n.shippingTotalDesign, design),
        line(l10n.shippingTotalShipping, shipping),
        KeyedSubtree(
          key: const ValueKey<String>('shipping-insured'),
          child: line(
            l10n.shippingInsuredAt(formatMoney(insuredAt, currency: currency)),
            insurance,
          ),
        ),
        line(l10n.shippingTotal, design + shipping + insurance, strong: true),
      ],
    );
  }
}

/// Loading layout: two rate rows and the duties line.
class _ShippingSkeleton extends StatelessWidget {
  const _ShippingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      key: ValueKey<String>('shipping-skeleton'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppBone(height: 56),
        SizedBox(height: AppLayoutTokens.itemGap),
        AppBone(height: 56),
        SizedBox(height: AppLayoutTokens.itemGap),
        AppBone(height: 14, width: 240),
      ],
    );
  }
}

/// The parcel, the customs lines and the duties note, for the designer (R48).
class ShippingDetails extends StatelessWidget {
  const ShippingDetails({
    required this.order,
    this.onEditParcel,
    this.onEditCustoms,
    super.key,
  });

  final Order order;

  /// Set while the designer may still correct the parcel or the customs
  /// lines; null leaves them read-only.
  final VoidCallback? onEditParcel;
  final VoidCallback? onEditCustoms;

  @override
  Widget build(BuildContext context) {
    final shipping = order.shipping;
    if (shipping == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final parcel = shipping.parcel;
    return Column(
      key: const ValueKey<String>('shipping-details'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSectionLabel(l10n.shippingDetailsHeading),
        const SizedBox(height: AppSpaceTokens.s12),
        AppSurface(
          padding: const EdgeInsets.all(AppLayoutTokens.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayoutTokens.itemGap,
            children: <Widget>[
              if (parcel != null || onEditParcel != null)
                _TrailingEdit(
                  editKey: const ValueKey<String>('edit-parcel'),
                  label: l10n.shippingEditParcel,
                  onEdit: onEditParcel,
                  child: parcel == null
                      ? const SizedBox.shrink()
                      : Text(
                          l10n.shippingParcelLine(
                            parcel.garmentType,
                            (parcel.weightG / 1000).toStringAsFixed(1),
                            parcel.lengthCm,
                            parcel.widthCm,
                            parcel.heightCm,
                          ),
                          style: context.appType.body.copyWith(
                            color: context.appColors.textPrimary,
                          ),
                        ),
                ),
              if (shipping.international)
                _TrailingEdit(
                  editKey: const ValueKey<String>('edit-customs'),
                  label: l10n.shippingEditCustoms,
                  onEdit: onEditCustoms,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppLayoutTokens.itemGap,
                    children: <Widget>[
                      for (final item in shipping.customs) ...<Widget>[
                        Text(
                          l10n.shippingCustomsLine(
                            item.description,
                            item.hsCode,
                          ),
                          style: context.appType.body.copyWith(
                            color: context.appColors.textPrimary,
                          ),
                        ),
                        Text(
                          l10n.shippingCustomsDeclared(
                            formatMoney(
                              item.declaredCents,
                              currency: order.currency,
                            ),
                            item.originCountry,
                          ),
                          style: context.appType.caption.copyWith(
                            color: context.appColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (shipping.dutiesNote.isNotEmpty) ...<Widget>[
                Text(
                  shipping.dutiesPayer == DutiesPayer.included
                      ? l10n.shippingDutiesIncluded
                      : l10n.shippingDutiesBuyer,
                  style: context.appType.bodyStrong.copyWith(
                    color: context.appColors.textPrimary,
                  ),
                ),
                Text(
                  shipping.dutiesNote,
                  style: context.appType.caption.copyWith(
                    color: context.appColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The designer's pickup address row (R48): needed before a shopper can be
/// quoted shipping; one address for every order.
class PickupAddressCard extends ConsumerStatefulWidget {
  const PickupAddressCard({super.key});

  @override
  ConsumerState<PickupAddressCard> createState() => _PickupAddressCardState();
}

class _PickupAddressCardState extends ConsumerState<PickupAddressCard> {
  bool _loaded = false;
  ShippingAddress? _address;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final address = await ref.read(orderRepositoryProvider).shipFrom();
      if (mounted) {
        setState(() {
          _address = address;
          _loaded = true;
        });
      }
    } on Object {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _edit() async {
    final saved = await showAddressSheet(
      context,
      title: context.l10n.pickupSheetTitle,
      contactLabel: context.l10n.pickupContactName,
      footer: context.l10n.pickupFooter,
      initial: _address,
      carrierDetails: true,
      onSave: (address) =>
          ref.read(orderRepositoryProvider).saveShipFrom(address),
    );
    if (saved != null && mounted) setState(() => _address = saved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final address = _address;
    return Column(
      key: const ValueKey<String>('pickup-address'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSectionLabel(l10n.pickupHeading),
        const SizedBox(height: AppSpaceTokens.s12),
        if (!_loaded)
          const Column(
            key: ValueKey<String>('pickup-skeleton'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[AppBone(height: 56)],
          )
        else
          AppSurface(
            padding: EdgeInsets.zero,
            child: AppListRow(
              title: address?.name ?? l10n.pickupAdd,
              detail: address == null
                  ? l10n.pickupAddLine
                  : <String>[
                      address.line1,
                      address.city,
                      address.postalCode,
                      address.country,
                    ].where((part) => part.isNotEmpty).join(', '),
              onPressed: () => unawaited(_edit()),
            ),
          ),
      ],
    );
  }
}

/// An address in a sheet, checked by the API per country: its field errors
/// land on the fields. Serves the pickup address and the delivery address.
Future<ShippingAddress?> showAddressSheet(
  BuildContext context, {
  required String title,
  required String contactLabel,
  required String footer,
  required Future<ShippingAddress> Function(ShippingAddress address) onSave,
  ShippingAddress? initial,
  bool carrierDetails = false,
}) {
  return Sheet.show<ShippingAddress>(
    context,
    title: title,
    child: _AddressForm(
      contactLabel: contactLabel,
      footer: footer,
      initial: initial,
      carrierDetails: carrierDetails,
      onSave: onSave,
    ),
  );
}

class _AddressForm extends ConsumerStatefulWidget {
  const _AddressForm({
    required this.contactLabel,
    required this.footer,
    required this.onSave,
    this.initial,
    this.carrierDetails = false,
  });

  final String contactLabel;
  final String footer;
  final ShippingAddress? initial;

  /// A pickup address also takes the email, company and tax ID the customs
  /// forms print.
  final bool carrierDetails;
  final Future<ShippingAddress> Function(ShippingAddress address) onSave;

  @override
  ConsumerState<_AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends ConsumerState<_AddressForm> {
  late final Map<String, TextEditingController> _c =
      <String, TextEditingController>{
        for (final (key, value) in <(String, String)>[
          ('name', widget.initial?.name ?? ''),
          ('line1', widget.initial?.line1 ?? ''),
          ('city', widget.initial?.city ?? ''),
          ('state', widget.initial?.state ?? ''),
          ('postal_code', widget.initial?.postalCode ?? ''),
          ('country', widget.initial?.country ?? ''),
          ('phone', widget.initial?.phone ?? ''),
          ('email', widget.initial?.email ?? ''),
          ('company', widget.initial?.company ?? ''),
          ('tax_id', widget.initial?.taxId ?? ''),
        ])
          key: TextEditingController(text: value),
      };
  Map<String, String> _errors = const <String, String>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // A new address starts on the account's own country, else the device's.
    if (widget.initial == null) {
      ref.listenManual<String?>(ownCountryProvider, (_, own) {
        final country = _c['country']!;
        if (own != null && country.text.isEmpty) country.text = own;
      }, fireImmediately: true);
    }
  }

  @override
  void dispose() {
    for (final controller in _c.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _optional(String key) {
    final text = _c[key]!.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _errors = const <String, String>{};
    });
    try {
      final saved = await widget.onSave(
        ShippingAddress(
          name: _c['name']!.text.trim(),
          phone: _c['phone']!.text.trim(),
          line1: _c['line1']!.text.trim(),
          city: _c['city']!.text.trim(),
          state: _c['state']!.text.trim(),
          postalCode: _c['postal_code']!.text.trim(),
          country: _c['country']!.text.trim().toUpperCase(),
          email: widget.carrierDetails ? _optional('email') : null,
          company: widget.carrierDetails ? _optional('company') : null,
          taxId: widget.carrierDetails ? _optional('tax_id') : null,
        ),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on OrderException catch (error) {
      if (mounted) setState(() => _errors = error.fields);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fields = <(String, String)>[
      ('name', widget.contactLabel),
      ('line1', l10n.requestAddressLine1),
      ('city', l10n.requestCity),
      ('state', l10n.requestState),
      ('postal_code', l10n.shippingPostalCode),
      ('country', l10n.requestCountry),
      ('phone', l10n.requestPhone),
      if (widget.carrierDetails) ...<(String, String)>[
        ('email', l10n.pickupEmail),
        ('company', '${l10n.pickupCompany} · ${l10n.pickupOptional}'),
        ('tax_id', '${l10n.pickupTaxId} · ${l10n.pickupOptional}'),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        for (final (key, label) in fields)
          if (key == 'country')
            CountryField(
              controller: _c[key]!,
              label: label,
              errorText: _errors[key],
            )
          else
            AppTextField(
              label: label,
              hintText: switch (key) {
                'name' => l10n.padRequestHintName,
                'line1' => l10n.padRequestHintAddress,
                'city' => l10n.padRequestHintCity,
                'state' => l10n.fieldHintState,
                'postal_code' => l10n.fieldHintPostalCode,
                'phone' => l10n.fieldHintPhone,
                'email' => l10n.fieldHintEmail,
                'company' => l10n.fieldHintCompany,
                _ => l10n.fieldHintTaxId,
              },
              controller: _c[key],
              errorText: _errors[key],
              invalid: _errors.containsKey(key),
            ),
        Button(
          label: l10n.shippingSaveAddress,
          expand: true,
          loading: _busy,
          onPressed: _busy ? null : () => unawaited(_save()),
        ),
        Text(
          widget.footer,
          style: context.appType.caption.copyWith(
            color: context.appColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// A section's content with its edit pencil at the trailing end, centred on
/// the content's first line; no pencil when [onEdit] is null.
class _TrailingEdit extends StatelessWidget {
  const _TrailingEdit({
    required this.editKey,
    required this.label,
    required this.onEdit,
    required this.child,
  });

  final Key editKey;
  final String label;
  final VoidCallback? onEdit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The 44 pencil centres on the first 24 line of the content.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: onEdit == null ? 0 : 10),
            child: child,
          ),
        ),
        if (onEdit != null)
          AppIconButton(
            key: editKey,
            icon: AppIcons.edit,
            semanticLabel: label,
            onPressed: onEdit,
          ),
      ],
    );
  }
}
