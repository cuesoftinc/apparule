import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// A buyer's view of a designer's collection: the terms the designer set,
/// the looks offered wholesale and, once the buyer is verified, their prices.
class WholesaleScreen extends ConsumerWidget {
  const WholesaleScreen({required this.username, super.key});

  final String username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final collection = ref.watch(wholesaleCollectionProvider(username));
    return LivePage(
      title: l10n.wholesaleTitle,
      body: switch (collection) {
        AsyncValue(:final value?) => _Collection(
          username: username,
          collection: value,
        ),
        AsyncError(:final error) when isNoAccess(error) =>
          LiveStateView.noAccess(title: l10n.wholesaleNeedsBuyer),
        AsyncError() => LiveStateView.empty(
          icon: AppIcons.bag,
          title: l10n.wholesaleClosed,
        ),
        _ => const _CollectionSkeleton(),
      },
    );
  }
}

class _Collection extends ConsumerStatefulWidget {
  const _Collection({required this.username, required this.collection});

  final String username;
  final WholesaleCollection collection;

  @override
  ConsumerState<_Collection> createState() => _CollectionState();
}

class _CollectionState extends ConsumerState<_Collection> {
  /// Pieces chosen per look and size.
  final Map<String, Map<String, int>> _qty = <String, Map<String, int>>{};
  final TextEditingController _note = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  int _unitsOf(WholesaleLook look) =>
      (_qty[look.postId]?.values ?? const <int>[]).fold(0, (a, b) => a + b);

  List<WholesaleLook> get _picked => <WholesaleLook>[
    for (final look in widget.collection.looks)
      if (_unitsOf(look) > 0) look,
  ];

  int get _totalUnits => _picked.fold(0, (sum, look) => sum + _unitsOf(look));

  int get _totalMinor => _picked.fold(
    0,
    (sum, look) => sum + (look.priceMinor ?? 0) * _unitsOf(look),
  );

  Set<String> get _currencies => <String>{
    for (final look in _picked) look.currency,
  };

  void _step(WholesaleLook look, String size, int by) {
    final sizes = _qty.putIfAbsent(look.postId, () => <String, int>{});
    final next = ((sizes[size] ?? 0) + by).clamp(0, 999);
    setState(() => next == 0 ? sizes.remove(size) : sizes[size] = next);
  }

  Future<void> _ask(BuildContext context) async {
    final l10n = context.l10n;
    final draft = await Sheet.show<(String, String)>(
      context,
      title: l10n.wholesaleAsk,
      child: const InquiryForm(),
    );
    if (draft == null || !context.mounted) return;
    Inquiry? made;
    final ok = await runAction(context, () async {
      made = await ref
          .read(wholesaleRepositoryProvider)
          .startInquiry(widget.username, subject: draft.$1, message: draft.$2);
    }, failureText: l10n.inquirySendFailed);
    if (!context.mounted || !ok) return;
    ref.invalidate(inquiriesProvider);
    showAppToast(context, l10n.inquirySentToast, kind: ToastKind.success);
    if (made != null) {
      unawaited(InquiryRoute(id: made!.id).push<void>(context));
    }
  }

  /// What a refused order says, with the numbers the API gave.
  String _belowMinimum(BelowMinimumFailure error) {
    final l10n = context.l10n;
    final terms = widget.collection.terms;
    if (error.postId case final id?) {
      final caption = widget.collection.looks
          .where((l) => l.postId == id)
          .map((l) => l.caption)
          .firstOrNull;
      return l10n.wholesaleShortLook(caption ?? '', error.minUnits ?? 1);
    }
    final minMinor = error.minOrderMinor;
    final totalMinor = error.totalMinor;
    final currency = terms.currency ?? _currencies.firstOrNull;
    if (minMinor != null &&
        totalMinor != null &&
        totalMinor < minMinor &&
        currency != null) {
      return l10n.wholesaleErrOrderValue(
        formatMoney(totalMinor, currency: currency),
        formatMoney(minMinor, currency: currency),
      );
    }
    return l10n.wholesaleErrOrderUnits(
      error.totalUnits ?? _totalUnits,
      error.minOrderUnits ?? terms.minOrderUnits,
    );
  }

  Future<void> _send() async {
    final l10n = context.l10n;
    setState(() => _sending = true);
    String? refused;
    WholesaleOrder? made;
    final ok = await runAction(context, () async {
      try {
        made = await ref
            .read(wholesaleRepositoryProvider)
            .placeOrder(
              widget.username,
              note: _note.text.trim(),
              lines: <OrderDraftLine>[
                for (final look in _picked)
                  for (final entry in _qty[look.postId]!.entries)
                    OrderDraftLine(
                      postId: look.postId,
                      sizeLabel: entry.key,
                      quantity: entry.value,
                    ),
              ],
            );
      } on Object catch (error) {
        if (error is! BelowMinimumFailure) rethrow;
        refused = _belowMinimum(error);
      }
    }, failureText: l10n.wholesaleOrderFailed);
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) return;
    if (refused != null) {
      showAppToast(context, refused!, kind: ToastKind.error);
      return;
    }
    ref.invalidate(wholesaleOrdersProvider);
    setState(() {
      _qty.clear();
      _note.clear();
    });
    showAppToast(
      context,
      l10n.wholesaleOrderSentToast,
      kind: ToastKind.success,
    );
    if (made != null) {
      unawaited(WholesaleOrderRoute(id: made!.id).push<void>(context));
    }
  }

  Future<void> _sample(WholesaleLook look) async {
    final l10n = context.l10n;
    final draft = await Sheet.show<(String, String)>(
      context,
      title: l10n.wholesaleSampleTitle,
      child: const _SampleForm(),
    );
    if (draft == null || !mounted) return;
    final ok = await runAction(context, () async {
      await ref
          .read(wholesaleRepositoryProvider)
          .requestSample(
            widget.username,
            postId: look.postId,
            sizeLabel: draft.$1,
            note: draft.$2,
          );
    }, failureText: l10n.wholesaleSampleFailed);
    if (!ok || !mounted) return;
    ref.invalidate(sampleRequestsProvider);
    showAppToast(
      context,
      l10n.wholesaleSampleSentToast,
      kind: ToastKind.success,
    );
  }

  Future<void> _exportLineSheet() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final origin = shareOrigin(context);
    String? csv;
    final ok = await runAction(context, () async {
      csv = await ref
          .read(wholesaleRepositoryProvider)
          .lineSheetCsv(widget.username);
    }, failureText: l10n.wholesaleLineSheetFailed);
    final text = csv;
    if (!ok || text == null) return;
    final fileName = 'line-sheet-${widget.username}.csv';
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[
            XFile.fromData(
              utf8.encode(text),
              mimeType: 'text/csv',
              name: fileName,
            ),
          ],
          fileNameOverrides: <String>[fileName],
          sharePositionOrigin: origin,
        ),
      );
    } on Object {
      await Clipboard.setData(ClipboardData(text: text));
      showAppToastOn(
        messenger,
        l10n.wholesaleLineSheetCopied,
        kind: ToastKind.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final collection = widget.collection;
    final terms = collection.terms;
    final muted = context.appType.body.copyWith(
      color: context.appColors.textSecondary,
    );
    final open = !collection.pricesLocked;
    final currencies = _currencies;
    final currency = currencies.length == 1 ? currencies.first : null;
    final shortfalls = <String>[
      for (final look in _picked)
        if (_unitsOf(look) < look.minUnits)
          l10n.wholesaleShortLook(look.caption, look.minUnits),
      if (_totalUnits > 0 && _totalUnits < terms.minOrderUnits)
        l10n.wholesaleShortOrderUnits(terms.minOrderUnits - _totalUnits),
      if (currency != null &&
          terms.minOrderMinor != null &&
          terms.currency == currency &&
          _totalUnits > 0 &&
          _totalMinor < terms.minOrderMinor!)
        l10n.wholesaleShortOrderValue(
          formatMoney(terms.minOrderMinor! - _totalMinor, currency: currency),
        ),
      if (currencies.length > 1) l10n.wholesaleMixedCurrency,
    ];
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        Text(collection.designerName, style: context.appType.heading),
        const SizedBox(height: AppSpaceTokens.s8),
        Text(l10n.wholesaleMinOrder(terms.minOrderUnits), style: muted),
        Text(l10n.wholesaleLead(terms.leadTimeDays), style: muted),
        if (terms.minOrderMinor != null && terms.currency != null)
          Text(
            l10n.wholesaleMinValue(
              formatMoney(terms.minOrderMinor!, currency: terms.currency!),
            ),
            style: muted,
          ),
        if (terms.terms.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s8),
          Text(terms.terms, style: context.appType.body),
        ],
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.wholesaleAsk,
          expand: true,
          onPressed: () => unawaited(_ask(context)),
        ),
        Row(
          children: <Widget>[
            Expanded(child: AppSectionHead(l10n.wholesaleLooks)),
            if (open && ref.capabilityOn(Capability.pressBuyers))
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppLayoutTokens.pageMargin,
                ),
                child: AppIconButton(
                  icon: AppIcons.download,
                  semanticLabel: l10n.wholesaleExportLineSheet,
                  onPressed: () => unawaited(_exportLineSheet()),
                ),
              ),
          ],
        ),
        if (collection.pricesLocked) ...<Widget>[
          AppBanner(message: l10n.wholesalePricesLocked),
          const SizedBox(height: AppSpaceTokens.s8),
        ],
        if (collection.looks.isEmpty)
          Text(l10n.wholesaleLooksEmpty, style: muted)
        else
          for (final look in collection.looks) ...<Widget>[
            AppFlatRow(
              icon: AppIcons.shirt,
              title: look.caption,
              detail: l10n.wholesaleFromUnits(look.minUnits),
              value: look.priceMinor == null
                  ? null
                  : formatMoney(look.priceMinor!, currency: look.currency),
              chevron: false,
            ),
            if (open && ref.capabilityOn(Capability.pressBuyers))
              _LookOrder(
                look: look,
                quantities: _qty[look.postId] ?? const <String, int>{},
                onStep: (size, by) => _step(look, size, by),
                onSample: () => unawaited(_sample(look)),
              ),
          ],
        if (open && ref.capabilityOn(Capability.pressBuyers)) ...<Widget>[
          AppSectionHead(l10n.wholesaleSummaryTitle),
          if (_totalUnits == 0)
            Text(l10n.wholesaleSummaryEmpty, style: muted)
          else ...<Widget>[
            Text(
              l10n.wholesaleSummaryUnits(_totalUnits),
              style: context.appType.bodyStrong,
            ),
            if (currency != null)
              Text(
                l10n.wholesaleSummaryTotal(
                  formatMoney(_totalMinor, currency: currency),
                ),
                style: context.appType.bodyStrong,
              ),
            for (final line in shortfalls)
              Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
                child: Text(
                  line,
                  style: context.appType.caption.copyWith(
                    color: context.appColors.stateTight,
                  ),
                ),
              ),
          ],
          const SizedBox(height: AppSpaceTokens.s12),
          AppTextField(
            label: l10n.wholesaleOrderNote,
            hintText: l10n.padRequestHintNotes,
            controller: _note,
            minLines: 2,
            maxLines: 4,
            maxLength: 500,
            enabled: !_sending,
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          Button(
            label: l10n.wholesaleSendOrder,
            expand: true,
            loading: _sending,
            onPressed: _sending || _totalUnits == 0 || shortfalls.isNotEmpty
                ? null
                : () => unawaited(_send()),
          ),
        ],
      ],
    );
  }
}

/// The size and quantity pickers of one look, and Request Sample.
class _LookOrder extends StatelessWidget {
  const _LookOrder({
    required this.look,
    required this.quantities,
    required this.onStep,
    required this.onSample,
  });

  final WholesaleLook look;
  final Map<String, int> quantities;
  final void Function(String size, int by) onStep;
  final VoidCallback onSample;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s4,
        AppSpaceTokens.s16,
        AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Wrap(
            spacing: AppSpaceTokens.s12,
            runSpacing: AppSpaceTokens.s4,
            children: <Widget>[
              for (final size in wholesaleSizes)
                _SizeStepper(
                  size: size,
                  quantity: quantities[size] ?? 0,
                  addLabel: l10n.wholesaleQtyAdd(size),
                  removeLabel: l10n.wholesaleQtyRemove(size),
                  onStep: (by) => onStep(size, by),
                ),
            ],
          ),
          Button(
            label: l10n.wholesaleRequestSample,
            kind: ButtonKind.secondary,
            size: ButtonSize.sm,
            onPressed: onSample,
          ),
        ],
      ),
    );
  }
}

class _SizeStepper extends StatelessWidget {
  const _SizeStepper({
    required this.size,
    required this.quantity,
    required this.addLabel,
    required this.removeLabel,
    required this.onStep,
  });

  final String size;
  final int quantity;
  final String addLabel;
  final String removeLabel;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(width: 32, child: Text(size, style: type.bodyStrong)),
        AppIconButton(
          icon: AppIcons.minus,
          semanticLabel: removeLabel,
          size: AppIconButtonSize.s,
          plain: true,
          onPressed: quantity == 0 ? null : () => onStep(-1),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            style: type.bodyStrong,
          ),
        ),
        AppIconButton(
          icon: AppIcons.plus,
          semanticLabel: addLabel,
          size: AppIconButtonSize.s,
          plain: true,
          onPressed: () => onStep(1),
        ),
      ],
    );
  }
}

/// The size and note of a sample request; pops `(size, note)`.
class _SampleForm extends StatefulWidget {
  const _SampleForm();

  @override
  State<_SampleForm> createState() => _SampleFormState();
}

class _SampleFormState extends State<_SampleForm> {
  final TextEditingController _note = TextEditingController();
  String _size = wholesaleSizes[2];

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Text(l10n.wholesaleSampleSize, style: context.appType.label),
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            for (final size in wholesaleSizes)
              AppChip(
                label: size,
                selected: size == _size,
                onPressed: () => setState(() => _size = size),
              ),
          ],
        ),
        AppTextField(
          label: l10n.wholesaleSampleNote,
          hintText: l10n.padRequestHintNotes,
          controller: _note,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
        ),
        Button(
          label: l10n.wholesaleRequestSample,
          expand: true,
          onPressed: () =>
              Navigator.of(context).pop((_size, _note.text.trim())),
        ),
      ],
    );
  }
}

/// The subject and message of a first inquiry; pops `(subject, message)`.
class InquiryForm extends StatefulWidget {
  const InquiryForm({super.key});

  @override
  State<InquiryForm> createState() => _InquiryFormState();
}

class _InquiryFormState extends State<InquiryForm> {
  final TextEditingController _subject = TextEditingController();
  final TextEditingController _message = TextEditingController();

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppTextField(
          label: l10n.inquirySubject,
          hintText: l10n.fieldHintSubject,
          controller: _subject,
          maxLength: 120,
        ),
        AppTextField(
          label: l10n.inquiryMessage,
          hintText: l10n.inquiryMessageHint,
          controller: _message,
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
        ),
        ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[_subject, _message]),
          builder: (context, _) => Button(
            label: l10n.inquirySend,
            expand: true,
            onPressed:
                _subject.text.trim().isEmpty || _message.text.trim().isEmpty
                ? null
                : () => Navigator.of(
                    context,
                  ).pop((_subject.text.trim(), _message.text.trim())),
          ),
        ),
      ],
    );
  }
}

/// The designer's collection while it loads, in the loaded layout: the name,
/// the terms lines, Ask, the Looks head, two looks with their size steppers
/// and Request Sample, then the order summary and Send Order.
class _CollectionSkeleton extends StatelessWidget {
  const _CollectionSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    Widget look() => Column(
      children: <Widget>[
        const AppFlatRowSkeleton(value: true, end: AppFlatSkeletonEnd.none),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s4,
            AppSpaceTokens.s16,
            AppSpaceTokens.s12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Wrap(
                spacing: AppSpaceTokens.s12,
                runSpacing: AppSpaceTokens.s4,
                children: <Widget>[
                  for (var i = 0; i < wholesaleSizes.length; i++)
                    const Skeleton.block(width: 140, height: 40, radius: 8),
                ],
              ),
              const SkeletonButton(size: ButtonSize.sm, width: 160),
            ],
          ),
        ),
      ],
    );
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        children: <Widget>[
          SkeletonText(style: type.heading, width: 200),
          const SizedBox(height: AppSpaceTokens.s8),
          SkeletonText(style: type.body, width: 160),
          SkeletonText(style: type.body, width: 120),
          const SizedBox(height: AppSpaceTokens.s16),
          const SkeletonButton(),
          const AppSectionHeadSkeleton(width: 72),
          look(),
          look(),
          const AppSectionHeadSkeleton(),
          SkeletonText(style: type.body, width: 200),
          const SizedBox(height: AppSpaceTokens.s12),
          SkeletonField(
            labelWidth: 72,
            height:
                2 * SkeletonText.lineHeight(type.body) + 2 * AppSpaceTokens.s12,
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          const SkeletonButton(),
        ],
      ),
    );
  }
}
