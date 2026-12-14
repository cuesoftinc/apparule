import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/measurements/data/capture_guide_flag.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The one capture entry gesture (mobile-implementation.md §10): guide on
/// first run, straight to the viewfinder once the persisted flag is set.
/// Shared by the ➕ chooser's "Take measurements" card (M-11), the C1b
/// interstitial, and the vault's capture option cards.
///
/// A-10b: a scan maps the customer's FULL tailor template, so capture is
/// template-gated exactly like manual entry — a null template interposes
/// the one-time chooser sheet before the flow opens.
///
/// [context] is the screen that asked and outlives the flow's awaits. The
/// providers are read through its container, never through a caller's
/// `WidgetRef`: a sheet row (the ➕ chooser) closes its sheet before the
/// account answers, and its ref then throws "Using ref when a widget is
/// about to or has been unmounted", which left Take Measurements dead.
Future<void> launchCaptureFlow(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // Both reads are auto-disposed providers: listened to until they answer,
  // so nothing disposes them half way.
  final templateRead = container.listen(
    manualTemplateProvider.future,
    (_, _) {},
  );
  final MeasurementTemplate? template;
  try {
    template = await templateRead.read();
  } finally {
    templateRead.close();
  }
  if (!context.mounted) return;
  if (template == null) {
    final picked = await _chooseTemplate(context, container);
    if (picked != true || !context.mounted) return;
  }
  // Without the upload gate no photo can be taken: skip the guide and land on
  // the capture route's quiet state, which offers tape entry.
  final uploads = container
      .read(capabilitiesProvider)
      .shows(Capability.uploadsImages);
  final guideRead = container.listen(
    captureGuideFlagProvider.future,
    (_, _) {},
  );
  final bool guideSeen;
  try {
    guideSeen = await guideRead.read();
  } finally {
    guideRead.close();
  }
  if (!context.mounted) return;
  if (guideSeen || !uploads) {
    await const CaptureRoute().push<void>(context);
  } else {
    await const CaptureGuideRoute().push<void>(context);
  }
}

/// The A-10 one-time chooser as a Sheet: the pick persists to the profile
/// (editable later in Settings) and refreshes [manualTemplate].
Future<bool?> _chooseTemplate(
  BuildContext context,
  ProviderContainer container,
) {
  return Sheet.show<bool>(
    context,
    title: context.l10n.manualTemplateTitle,
    bodyPadding: EdgeInsets.zero,
    child: Builder(
      builder: (sheetContext) {
        final l10n = sheetContext.l10n;
        final theme = Theme.of(sheetContext);
        final colors = theme.extension<AppColors>()!;
        final typography = theme.extension<AppTypography>()!;
        Future<void> pick(MeasurementTemplate template) async {
          await container
              .read(profileRepositoryProvider)
              .setMeasurementTemplate(template);
          container.invalidate(manualTemplateProvider);
          if (sheetContext.mounted) Navigator.of(sheetContext).pop(true);
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s4,
            AppSpaceTokens.s20,
            AppSpaceTokens.s20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Text(
                l10n.manualTemplateBody,
                style: typography.caption.copyWith(color: colors.textSecondary),
              ),
              Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  Expanded(
                    child: Button(
                      label: l10n.manualTemplateWomen,
                      kind: ButtonKind.secondary,
                      expand: true,
                      onPressed: () => pick(MeasurementTemplate.women),
                    ),
                  ),
                  Expanded(
                    child: Button(
                      label: l10n.manualTemplateMen,
                      kind: ButtonKind.secondary,
                      expand: true,
                      onPressed: () => pick(MeasurementTemplate.men),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}
