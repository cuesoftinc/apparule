import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `CaptureOptionCard` set's `mode` axis (66:721) — canonical
/// copy rides the enum (the Figma masters carry it). `photo-upload` was
/// renamed from `webcam-upload` in the M-12 webcam purge (web capture is
/// upload-only; mobile keeps the live guided camera — "Use your camera"
/// is the mobile C7 string, web B4 instances override to upload
/// phrasing); the subtitle carries the two-photo canon (M-10).
enum CaptureOptionMode {
  photoUpload(AppIcons.camera),
  manualEntry(AppIcons.pencilRuler);

  const CaptureOptionMode(this.icon);

  final IconData icon;

  String title(AppLocalizations l10n) => switch (this) {
    photoUpload => l10n.measureOptionCameraTitle,
    manualEntry => l10n.measureOptionManualTitle,
  };

  String body(AppLocalizations l10n) => switch (this) {
    photoUpload => l10n.measureOptionCameraBody,
    manualEntry => l10n.measureOptionManualBody,
  };
}

/// CaptureOptionCard — the Figma `CaptureOptionCard` set (66:721); web
/// sibling `CaptureOptionCard.tsx` (B4 vault entry cards). The C7 vault
/// entry choice: camera capture vs manual entry. Soft accent-tint disc
/// (12% accent-start) with an accent glyph, title/body copy, trailing
/// chevron.
class CaptureOptionCard extends StatelessWidget {
  const CaptureOptionCard({required this.mode, this.onTap, super.key});

  final CaptureOptionMode mode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          decoration: BoxDecoration(
            color: colors.bgElev,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(radii.card),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.accentStart.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(radii.pill),
                ),
                child: Icon(
                  mode.icon,
                  size: AppIconTokens.sm,
                  color: colors.accentStart,
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      mode.title(context.l10n),
                      style: typography.body14.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s2),
                    Text(
                      mode.body(context.l10n),
                      style: typography.caption13.copyWith(color: colors.text2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s8),
              Icon(
                AppIcons.chevronRight,
                size: AppIconTokens.small,
                color: colors.text2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
