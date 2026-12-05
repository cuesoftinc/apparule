import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:material_ui/material_ui.dart';

/// The word the confirmation field must hold before deletion is allowed.
const String kDeleteConfirmKeyword = 'DELETE';

/// Settings · Delete Account · Confirm (Figma 68:943 iOS, 69:984 Android):
/// "Are You Sure?" with the typed DELETE input (focused, the Input focus
/// state), "Delete My Account" armed only by the typed keyword, and "Keep My
/// Account". Pops with `true` on confirm and `false` on keep; the back button
/// returns to the previous step.
class DeleteConfirmScreen extends StatefulWidget {
  const DeleteConfirmScreen({super.key});

  @override
  State<DeleteConfirmScreen> createState() => _DeleteConfirmScreenState();
}

class _DeleteConfirmScreenState extends State<DeleteConfirmScreen> {
  final TextEditingController _confirm = TextEditingController();
  bool _armed = false;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;

    return AppHeaderPage(
      heading: l10n.deleteAccountHeading,
      backLabel: l10n.settingsBack,
      onBack: () => Navigator.of(context).pop(),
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
            AppTextField(
              label: l10n.deleteConfirmFieldLabel,
              controller: _confirm,
              helperText: l10n.deleteConfirmHelper,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              onChanged: (value) {
                final armed = value.trim() == kDeleteConfirmKeyword;
                if (armed != _armed) setState(() => _armed = armed);
              },
            ),
          ],
        ),
      ),
      actions: <Widget>[
        Button(
          label: l10n.deleteAccountDelete,
          kind: ButtonKind.destructive,
          expand: true,
          onPressed: _armed ? () => Navigator.of(context).pop(true) : null,
        ),
        Button(
          label: l10n.deleteAccountKeep,
          kind: ButtonKind.secondary,
          expand: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
  }
}
