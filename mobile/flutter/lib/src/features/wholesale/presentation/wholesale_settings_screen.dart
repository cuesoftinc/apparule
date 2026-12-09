import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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
        _ => const Center(child: CircularProgressIndicator()),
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
    final ok = await runAction(
      context,
      () async {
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
      },
      failureText: l10n.wholesaleSettingsSaveFailed,
    );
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
          controller: _units,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.wholesaleLeadField,
          controller: _lead,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.wholesaleTermsField,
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
