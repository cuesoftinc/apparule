import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// AppSelectField — a designed stand-in for a native select: it draws the
/// Figma `Input` field (52 px, strong hairline, medium radius, label above,
/// helper below) and opens a sheet of [AppChoiceRow]s through
/// `showAppSelectSheet`. The Figma file has no select
/// master yet, so this composes the Input and Choice Row masters.
class AppSelectField extends StatelessWidget {
  const AppSelectField({
    required this.onPressed,
    this.label,
    this.value,
    this.hintText,
    this.helperText,
    this.errorText,
    this.icon = LucideIcons.chevronDown,
    this.focusNode,
    super.key,
  });

  final String? label;

  /// The chosen value's text; the hint shows while null.
  final String? value;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final IconData icon;

  /// Opens the picker; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.md);
    final error = errorText != null;
    final helper = errorText ?? helperText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (label != null) ...<Widget>[
          Text(
            label!,
            style: typography.label.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s6),
        ],
        Builder(
          builder: (anchor) => AppPressable(
            onPressed: onPressed == null
                ? null
                : () {
                    SelectAnchor.mark(anchor);
                    onPressed!();
                  },
            focusNode: focusNode,
            semanticLabel: <String>[
              ?label,
              value ?? hintText ?? '',
            ].where((part) => part.isNotEmpty).join(', '),
            excludeSemantics: true,
            builder: (context, state) => appDim(
              state,
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s16,
                      vertical: AppSpaceTokens.s12,
                    ),
                    decoration: BoxDecoration(
                      color: colors.bgSurface,
                      borderRadius: radius,
                      border: Border.all(
                        color: error ? colors.stateDanger : colors.lineStrong,
                        width: error ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            value ?? hintText ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: typography.body.copyWith(
                              color: value == null
                                  ? colors.textSecondary
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpaceTokens.s8),
                        Icon(icon, size: 20, color: colors.textSecondary),
                      ],
                    ),
                  ),
                  ...appControlOverlays(context, state, radius: radius),
                ],
              ),
            ),
          ),
        ),
        if (helper != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s6),
          Text(
            helper,
            style: typography.caption.copyWith(
              color: error ? colors.stateDanger : colors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

/// The select field just tapped, so the picker it opens sits beside it on a
/// tablet. A field marks itself as it opens its picker; [showAppSelectSheet]
/// takes the mark (once) when it opens.
abstract final class SelectAnchor {
  static BuildContext? _field;

  /// Marks [field] as the field opening a picker.
  static void mark(BuildContext field) => _field = field;

  static BuildContext? _take() {
    final field = _field;
    _field = null;
    return field != null && field.mounted ? field : null;
  }
}

/// One option of [showAppSelectSheet].
@immutable
class AppSelectOption<T> {
  const AppSelectOption({
    required this.value,
    required this.label,
    this.detail,
  });

  final T value;
  final String label;
  final String? detail;
}

/// Opens a picker of radio [AppChoiceRow]s and returns the tapped option's
/// value, or `null` when dismissed: a popover beside the field on a tablet
/// window (the date, time and currency pickers' own pattern), the bottom
/// sheet on a phone.
Future<T?> showAppSelectSheet<T>(
  BuildContext context, {
  required String title,
  required List<AppSelectOption<T>> options,
  T? selected,
}) {
  final anchor = SelectAnchor._take();
  final child = Builder(
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        for (final option in options)
          AppChoiceRow(
            title: option.label,
            detail: option.detail,
            selected: option.value == selected,
            onChanged: (_) => Navigator.of(sheetContext).pop(option.value),
          ),
      ],
    ),
  );
  if (anchor == null) {
    return Sheet.show<T>(context, title: title, child: child);
  }
  return Sheet.showAnchored<T>(
    context,
    anchor: anchor,
    title: title,
    child: child,
  );
}
