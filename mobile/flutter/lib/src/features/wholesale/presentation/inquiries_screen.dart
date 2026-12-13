import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Every wholesale thread the signed-in account is a party to, as buyer or as
/// designer.
class InquiriesScreen extends ConsumerWidget {
  const InquiriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final list = ref.watch(inquiriesProvider);
    return LivePage(
      title: l10n.inquiriesTitle,
      body: switch (list) {
        AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
          LiveStateView.empty(
            icon: AppIcons.messages,
            title: l10n.inquiriesEmpty,
          ),
        AsyncValue(:final value?) => PagedChildrenView<Inquiry>(
          state: value,
          notifier: ref.read(inquiriesProvider.notifier),
          skeleton: const AppFlatRowSkeleton(value: true),
          padding: EdgeInsets.zero,
          screenInsets: false,
          systemPadding: true,
          children: <Widget>[
            for (final inquiry in value.items)
              AppFlatRow(
                icon: AppIcons.messages,
                title: inquiry.subject,
                detail: inquiry.lastMessage,
                value: inquiry.open
                    ? formatAgo(inquiry.lastMessageAt)
                    : l10n.inquiryClosed,
                onPressed: () =>
                    unawaited(InquiryRoute(id: inquiry.id).push<void>(context)),
              ),
          ],
        ),
        AsyncError() => LiveLoadFailed(
          title: l10n.inquiriesLoadFailedTitle,
          onRetry: () => ref.invalidate(inquiriesProvider),
        ),
        _ => const AppFlatSkeleton(value: true),
      },
    );
  }
}

/// One wholesale thread: the messages, a reply box, the designer's quote and
/// closing the inquiry.
class InquiryScreen extends ConsumerStatefulWidget {
  const InquiryScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<InquiryScreen> createState() => _InquiryScreenState();
}

class _InquiryScreenState extends ConsumerState<InquiryScreen> {
  final TextEditingController _body = TextEditingController();
  final TextEditingController _units = TextEditingController();
  final TextEditingController _price = TextEditingController();
  final TextEditingController _lead = TextEditingController();
  bool _quoting = false;
  bool _sending = false;

  @override
  void dispose() {
    for (final c in <TextEditingController>[_body, _units, _price, _lead]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send(Inquiry inquiry) async {
    final l10n = context.l10n;
    WholesaleQuote? quote;
    if (_quoting) {
      final units = int.tryParse(_units.text.trim());
      final price = double.tryParse(_price.text.trim());
      final lead = int.tryParse(_lead.text.trim());
      final currency = ref.read(viewerCurrencyProvider);
      if (units == null ||
          price == null ||
          lead == null ||
          price <= 0 ||
          currency == null) {
        return;
      }
      quote = WholesaleQuote(
        minUnits: units,
        unitPriceMinor: (price * 100).round(),
        currency: currency,
        leadTimeDays: lead,
      );
    }
    setState(() => _sending = true);
    final ok = await runAction(context, () async {
      await ref
          .read(wholesaleRepositoryProvider)
          .reply(inquiry.id, _body.text.trim(), quote: quote);
    }, failureText: l10n.inquirySendFailed);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _body.clear();
      setState(() => _quoting = false);
      ref
        ..invalidate(inquiryProvider(widget.id))
        ..invalidate(inquiriesProvider);
    }
  }

  Future<void> _close(Inquiry inquiry) async {
    final ok = await runAction(
      context,
      () => ref.read(wholesaleRepositoryProvider).close(inquiry.id),
    );
    if (ok && mounted) {
      ref
        ..invalidate(inquiryProvider(widget.id))
        ..invalidate(inquiriesProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final thread = ref.watch(inquiryProvider(widget.id));
    return LivePage(
      title: thread.value?.subject ?? l10n.inquiriesTitle,
      body: switch (thread) {
        AsyncValue(:final value?) => _thread(context, value),
        AsyncError() => LiveLoadFailed(
          title: l10n.inquiriesLoadFailedTitle,
          onRetry: () => ref.invalidate(inquiryProvider(widget.id)),
        ),
        _ => const _ThreadSkeleton(),
      },
    );
  }

  Widget _thread(BuildContext context, Inquiry inquiry) {
    final l10n = context.l10n;
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            children: <Widget>[
              if (inquiry.asDesigner && !inquiry.buyerVerified)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
                  child: Text(
                    l10n.inquiryUnverifiedBuyer(inquiry.storeName),
                    style: context.appType.caption,
                  ),
                ),
              for (final message in inquiry.messages)
                _Bubble(
                  message: message,
                  mine: message.senderId == inquiry.buyerId
                      ? !inquiry.asDesigner
                      : inquiry.asDesigner,
                ),
            ],
          ),
        ),
        if (inquiry.open)
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                if (_quoting) ...<Widget>[
                  AppTextField(
                    label: l10n.inquiryQuoteUnits,
                    hintText: l10n.fieldHintCount,
                    controller: _units,
                    keyboardType: TextInputType.number,
                  ),
                  AppTextField(
                    label: l10n.inquiryQuotePrice,
                    hintText: l10n.fieldHintAmount,
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  AppTextField(
                    label: l10n.inquiryQuoteLead,
                    hintText: l10n.fieldHintLeadDays,
                    controller: _lead,
                    keyboardType: TextInputType.number,
                  ),
                ],
                AppTextField(
                  hintText: l10n.inquiryReplyHint,
                  controller: _body,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2000,
                ),
                Row(
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Expanded(
                      child: Button(
                        label: l10n.inquirySend,
                        loading: _sending,
                        onPressed: _sending
                            ? null
                            : () => unawaited(_send(inquiry)),
                      ),
                    ),
                    if (inquiry.asDesigner)
                      Button(
                        label: _quoting
                            ? l10n.inquiryQuoteOff
                            : l10n.inquiryQuote,
                        kind: ButtonKind.secondary,
                        onPressed: () => setState(() => _quoting = !_quoting),
                      ),
                    Button(
                      label: l10n.inquiryClose,
                      kind: ButtonKind.secondary,
                      onPressed: () => unawaited(_close(inquiry)),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Text(l10n.inquiryClosed, style: context.appType.caption),
          ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});

  final InquiryMessage message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final quote = message.quote;
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
        padding: const EdgeInsets.all(AppSpaceTokens.s12),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: mine ? colors.accentTint : colors.bgRaised,
          borderRadius: BorderRadius.circular(AppRadiusTokens.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s4,
          children: <Widget>[
            Text(message.body, style: context.appType.body),
            if (quote != null)
              Text(
                l10n.inquiryQuoteLine(
                  quote.minUnits,
                  formatMoney(quote.unitPriceMinor, currency: quote.currency),
                  quote.leadTimeDays,
                ),
                style: context.appType.bodyStrong,
              ),
            Text(
              formatClock(message.createdAt),
              style: context.appType.caption,
            ),
          ],
        ),
      ),
    );
  }
}

/// A thread while it loads: two message bubbles, the reply field and the Send
/// and Close buttons, in the loaded thread's layout.
class _ThreadSkeleton extends StatelessWidget {
  const _ThreadSkeleton();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    const radius = AppRadiusTokens.md;
    Widget bubble({required bool mine, required double width}) => Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
        child: SizedBox(
          width: width,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s4,
                children: <Widget>[
                  SkeletonTextBar(style: type.body, width: width - 48),
                  SkeletonTextBar(style: type.caption, width: 48),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpaceTokens.s16),
              children: <Widget>[
                bubble(mine: false, width: 280),
                bubble(mine: true, width: 220),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(
                  width: double.infinity,
                  height: kFieldMinHeight,
                  radius: context.appRadii.md,
                ),
                const Row(
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Expanded(child: SkeletonButton()),
                    SkeletonButton(width: 96),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
