import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/loading_state.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The word the confirmation field must hold before deletion is allowed.
const String kDeleteConfirmKeyword = 'DELETE';

/// Settings · Delete Account · Confirm (Figma 68:943 iOS, 69:984 Android):
/// the typed DELETE input (focused, the Input focus state), "Delete My
/// Account" armed only by the typed keyword, and "Keep My Account". The
/// confirm asks for the deletion itself: Loading draws "Deleting your
/// account" under the input (693:25073), a refusal draws the error under the
/// input and keeps the form (693:25119). Pops with `true` once the deletion
/// is requested and `false` on keep; the back button returns to the previous
/// step.
class DeleteConfirmScreen extends ConsumerStatefulWidget {
  const DeleteConfirmScreen({super.key});

  @override
  ConsumerState<DeleteConfirmScreen> createState() =>
      _DeleteConfirmScreenState();
}

class _DeleteConfirmScreenState extends ConsumerState<DeleteConfirmScreen> {
  final TextEditingController _confirm = TextEditingController();
  bool _armed = false;
  bool _deleting = false;
  bool _failed = false;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _deleting = true;
      _failed = false;
    });
    try {
      // The API refuses while orders are open.
      await ref.read(settingsViewModelProvider.notifier).requestDeletion();
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) {
        setState(() {
          _deleting = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;

    final form = <Widget>[
      AppTextField(
        label: l10n.deleteConfirmFieldLabel,
        controller: _confirm,
        helperText: l10n.deleteConfirmHelper,
        errorText: _failed ? l10n.deleteConfirmError : null,
        readOnly: _deleting,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.done,
        onChanged: (value) {
          final armed = value.trim() == kDeleteConfirmKeyword;
          if (armed != _armed) setState(() => _armed = armed);
        },
      ),
      if (_deleting) LoadingState(label: l10n.deleteConfirmLoading),
    ];
    final actions = <Widget>[
      Button(
        label: l10n.deleteAccountDelete,
        kind: ButtonKind.destructive,
        expand: true,
        loading: _deleting,
        loadingLabel: l10n.deleteAccountDelete,
        onPressed: _armed && !_deleting ? _delete : null,
      ),
      Button(
        label: l10n.deleteAccountKeep,
        kind: ButtonKind.secondary,
        expand: true,
        onPressed: () {
          if (!_deleting) Navigator.of(context).pop(false);
        },
      ),
    ];
    // An iPad window: the page beside the account's own photo (C84).
    if (isYouFormWide(context)) {
      return YouFormPage(
        media: switch (ref.watch(settingsViewModelProvider).value) {
          final profile? => YouAccountMedia(
            name: profile.displayName,
            username: profile.username,
            image: seedMediaImageOrNull(profile.avatarUrl),
          ),
          null => const SizedBox.expand(),
        },
        title: l10n.deleteAccountHeading,
        backLabel: l10n.settingsBack,
        onBack: () {
          if (!_deleting) Navigator.of(context).pop();
        },
        lead: AppPageLead(subtitle: l10n.deleteConfirmLead),
        fields: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s12,
          children: form,
        ),
        actions: actions,
      );
    }

    return AppHeaderPage(
      heading: l10n.deleteAccountHeading,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (!_deleting) Navigator.of(context).pop();
      },
      body: SingleChildScrollView(
        padding: appScrollPadding(
          context,
          const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            AppSpaceTokens.s12,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Text(
              l10n.deleteConfirmLead,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
            ...form,
          ],
        ),
      ),
      actions: actions,
    );
  }
}
