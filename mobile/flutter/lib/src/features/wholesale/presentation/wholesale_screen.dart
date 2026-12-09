import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Collection extends ConsumerWidget {
  const _Collection({required this.username, required this.collection});

  final String username;
  final WholesaleCollection collection;

  Future<void> _ask(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final draft = await Sheet.show<(String, String)>(
      context,
      title: l10n.wholesaleAsk,
      child: const InquiryForm(),
    );
    if (draft == null || !context.mounted) return;
    Inquiry? made;
    final ok = await runAction(
      context,
      () async {
        made = await ref
            .read(wholesaleRepositoryProvider)
            .startInquiry(username, subject: draft.$1, message: draft.$2);
      },
      failureText: l10n.inquirySendFailed,
    );
    if (!context.mounted || !ok) return;
    ref.invalidate(inquiriesProvider);
    showAppToast(context, l10n.inquirySentToast, kind: ToastKind.success);
    if (made != null) {
      unawaited(InquiryRoute(id: made!.id).push<void>(context));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final terms = collection.terms;
    final muted = context.appType.body.copyWith(
      color: context.appColors.textSecondary,
    );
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
          onPressed: () => unawaited(_ask(context, ref)),
        ),
        AppSectionHead(l10n.wholesaleLooks),
        if (collection.pricesLocked)
          AppBanner(message: l10n.wholesalePricesLocked),
        if (collection.looks.isEmpty)
          Text(l10n.wholesaleLooksEmpty, style: muted)
        else
          for (final look in collection.looks)
            AppFlatRow(
              icon: AppIcons.shirt,
              title: look.caption,
              detail: l10n.wholesaleFromUnits(look.minUnits),
              value: look.priceMinor == null
                  ? null
                  : formatMoney(look.priceMinor!, currency: look.currency),
              chevron: false,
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
                : () => Navigator.of(context).pop((
                    _subject.text.trim(),
                    _message.text.trim(),
                  )),
          ),
        ),
      ],
    );
  }
}
