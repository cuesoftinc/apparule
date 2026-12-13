import 'dart:async';

import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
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
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The designer's wholesale terms: whether buyers see the collection, the
/// minimum order and the lead time.
class WholesaleSettingsScreen extends ConsumerWidget {
  const WholesaleSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final terms = ref.watch(myWholesaleTermsProvider);
    return LivePage(
      title: l10n.wholesaleSettingsTitle,
      body: switch (terms) {
        AsyncValue(:final value?) => _SettingsForm(initial: value),
        AsyncError() => LiveLoadFailed(
          title: l10n.wholesaleSettingsLoadFailed,
          onRetry: () => ref.invalidate(myWholesaleTermsProvider),
        ),
        _ => LiveFormSkeleton(
          intro: 2,
          fields: <Widget>[
            const SkeletonFlatRow(),
            const SkeletonLabeledField(labelWidth: 96),
            const SkeletonLabeledField(labelWidth: 80),
            SkeletonLabeledField(
              labelWidth: 72,
              height: LiveFormSkeleton.multilineHeight(context),
            ),
          ],
        ),
      },
    );
  }
}

class _SettingsForm extends ConsumerStatefulWidget {
  const _SettingsForm({required this.initial});

  final WholesaleTerms initial;

  @override
  ConsumerState<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends ConsumerState<_SettingsForm> {
  late final TextEditingController _units;
  late final TextEditingController _lead;
  late final TextEditingController _terms;
  late bool _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final t = widget.initial;
    _units = TextEditingController(text: '${t.minOrderUnits}');
    _lead = TextEditingController(text: '${t.leadTimeDays}');
    _terms = TextEditingController(text: t.terms);
    _enabled = t.enabled;
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[_units, _lead, _terms]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = context.l10n;
    final units = int.tryParse(_units.text.trim());
    final lead = int.tryParse(_lead.text.trim());
    if (units == null || lead == null || units < 1 || lead < 1) {
      showAppToast(
        context,
        l10n.wholesaleSettingsInvalid,
        kind: ToastKind.error,
      );
      return;
    }
    setState(() => _saving = true);
    final ok = await runAction(context, () async {
      await ref
          .read(wholesaleRepositoryProvider)
          .saveTerms(
            WholesaleTerms(
              enabled: _enabled,
              minOrderUnits: units,
              leadTimeDays: lead,
              terms: _terms.text.trim(),
              minOrderMinor: widget.initial.minOrderMinor,
              currency: widget.initial.currency,
            ),
          );
    }, failureText: l10n.wholesaleSettingsSaveFailed);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ref.invalidate(myWholesaleTermsProvider);
      showAppToast(context, l10n.wholesaleSavedToast, kind: ToastKind.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final digits = <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly];
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        Text(
          l10n.wholesaleSettingsIntro,
          style: context.appType.body.copyWith(
            color: context.appColors.textSecondary,
          ),
        ),
        AppFlatRow.toggle(
          icon: AppIcons.bag,
          title: l10n.wholesaleEnabled,
          detail: l10n.wholesaleEnabledMeta,
          value: _enabled,
          onChanged: _saving ? null : (v) => setState(() => _enabled = v),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.wholesaleMinOrderField,
          hintText: l10n.fieldHintCount,
          controller: _units,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.wholesaleLeadField,
          hintText: l10n.fieldHintLeadDays,
          controller: _lead,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.wholesaleTermsField,
          hintText: l10n.fieldHintTerms,
          controller: _terms,
          minLines: 3,
          maxLines: 6,
          maxLength: 1000,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.pressSave,
          expand: true,
          loading: _saving,
          onPressed: _saving ? null : () => unawaited(_save()),
        ),
        const _LooksSection(),
        AppFlatRow(
          icon: AppIcons.messages,
          title: l10n.inquiriesTitle,
          onPressed: () =>
              unawaited(const InquiriesRoute().push<void>(context)),
        ),
      ],
    );
  }
}

/// The designer's looks, each with its wholesale price; a tap prices it.
class _LooksSection extends ConsumerWidget {
  const _LooksSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final looks = ref.watch(myWholesaleLooksProvider).value;
    if (looks == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppSectionHead(l10n.wholesaleMyLooks),
        if (looks.isEmpty)
          Text(
            l10n.wholesaleLooksEmpty,
            style: context.appType.body.copyWith(
              color: context.appColors.textSecondary,
            ),
          )
        else
          for (final look in looks)
            AppFlatRow(
              icon: AppIcons.bag,
              title: look.caption,
              detail: look.priceMinor == null
                  ? l10n.wholesaleFromUnits(look.minUnits)
                  : '${formatMoney(
                          look.priceMinor!,
                          currency: look.currency,
                        )} · '
                        '${l10n.wholesaleFromUnits(look.minUnits)}',
              onPressed: () => unawaited(_edit(context, ref, look)),
            ),
      ],
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    WholesaleLook look,
  ) async {
    final changed = await Sheet.show<bool>(
      context,
      title: look.caption,
      child: _LookForm(look: look),
    );
    if (changed ?? false) ref.invalidate(myWholesaleLooksProvider);
  }
}

class _LookForm extends ConsumerStatefulWidget {
  const _LookForm({required this.look});

  final WholesaleLook look;

  @override
  ConsumerState<_LookForm> createState() => _LookFormState();
}

class _LookFormState extends ConsumerState<_LookForm> {
  late final TextEditingController _price;
  late final TextEditingController _currency;
  late final TextEditingController _units;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final look = widget.look;
    final price = look.priceMinor;
    _price = TextEditingController(
      text: price == null ? '' : (price / 100).toString(),
    );
    _currency = TextEditingController(text: look.currency);
    _units = TextEditingController(text: '${look.minUnits}');
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[_price, _currency, _units]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = context.l10n;
    final price = double.tryParse(_price.text.trim());
    final units = int.tryParse(_units.text.trim());
    final code = _currency.text.trim().toUpperCase();
    if (price == null ||
        price <= 0 ||
        units == null ||
        units < 1 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
      showAppToast(context, l10n.wholesaleLookInvalid, kind: ToastKind.error);
      return;
    }
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => ref
          .read(wholesaleRepositoryProvider)
          .saveLook(
            widget.look.postId,
            priceMinor: (price * 100).round(),
            currency: code,
            minUnits: units,
          ),
      failureText: l10n.wholesaleLookSaveFailed,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  Future<void> _remove() async {
    final ok = await runAction(
      context,
      () =>
          ref.read(wholesaleRepositoryProvider).removeLook(widget.look.postId),
      failureText: context.l10n.wholesaleLookSaveFailed,
    );
    if (ok && mounted) Navigator.of(context).pop(true);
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
          label: l10n.wholesaleLookPrice,
          hintText: l10n.fieldHintAmount,
          controller: _price,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          enabled: !_saving,
        ),
        AppTextField(
          label: l10n.wholesaleLookCurrency,
          hintText: l10n.fieldHintCurrencyCode,
          controller: _currency,
          maxLength: 3,
          enabled: !_saving,
        ),
        AppTextField(
          label: l10n.wholesaleLookMinUnits,
          hintText: l10n.fieldHintCount,
          controller: _units,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          enabled: !_saving,
        ),
        Button(
          label: l10n.pressSave,
          expand: true,
          loading: _saving,
          onPressed: _saving ? null : () => unawaited(_save()),
        ),
        if (widget.look.priceMinor != null)
          Button(
            label: l10n.wholesaleLookRemove,
            kind: ButtonKind.quietDanger,
            expand: true,
            onPressed: _saving ? null : () => unawaited(_remove()),
          ),
      ],
    );
  }
}
