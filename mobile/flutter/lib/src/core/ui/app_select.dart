import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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
    this.icon = AppIcons.chevronDown,
    this.focusNode,
    this.underline = false,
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

  /// The flat iPad field: no box, a hairline under the value.
  final bool underline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(underline ? radii.sm : radii.md);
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
          const SizedBox(height: AppSpaceTokens.s8),
        ],
        AppPressable(
          onPressed: onPressed,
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
                  constraints: const BoxConstraints(minHeight: kFieldMinHeight),
                  padding: EdgeInsets.symmetric(
                    horizontal: underline ? 0 : AppSpaceTokens.s16,
                    vertical: underline ? 0 : AppSpaceTokens.s12,
                  ),
                  decoration: underline
                      ? BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: error
                                  ? colors.stateDanger
                                  : colors.lineHairline,
                              width: error ? 1.5 : 1,
                            ),
                          ),
                        )
                      : BoxDecoration(
                          color: colors.bgSurface,
                          borderRadius: radius,
                          border: Border.all(
                            color: error
                                ? colors.stateDanger
                                : colors.lineStrong,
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
                      Icon(
                        icon,
                        size: AppIconTokens.sm,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
                ...appControlOverlays(context, state, radius: radius),
              ],
            ),
          ),
        ),
        if (helper != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s8),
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

/// Opens a sheet of radio [AppChoiceRow]s and returns the tapped option's
/// value, or `null` when dismissed. A list longer than [searchAbove] options
/// gets a search field (names found as the web's search select finds them:
/// accents, case and punctuation ignored, best matches first) and opens
/// scrolled to the [selected] one.
Future<T?> showAppSelectSheet<T>(
  BuildContext context, {
  required String title,
  required List<AppSelectOption<T>> options,
  T? selected,
  int searchAbove = 12,
}) {
  if (options.length <= searchAbove) {
    return Sheet.show<T>(
      context,
      title: title,
      child: Builder(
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
      ),
    );
  }
  return Sheet.showBuilt<T>(
    context,
    (route) => Padding(
      // The sheet rides on the keyboard.
      padding: EdgeInsets.only(
        bottom: route.windowClass.isCompact
            ? MediaQuery.viewInsetsOf(route).bottom
            : 0,
      ),
      child: Sheet(
        title: title,
        bodyPadding: EdgeInsets.zero,
        child: _SearchSelectBody<T>(options: options, selected: selected),
      ),
    ),
  );
}

/// The text a name is matched on: lower case, no accents, no punctuation.
String _searchKey(String text) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final at = from.indexOf(char);
    if (at >= 0) {
      buffer.write(to[at]);
    } else if (RegExp('[-–—/]').hasMatch(char)) {
      buffer.write(' ');
    } else if (RegExp(r'[\p{L}\p{N}\s]', unicode: true).hasMatch(char)) {
      buffer.write(char);
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// [options] the [query] finds, best first: an exact name, names that start
/// with it, names with a word that starts with it, then names containing it.
List<AppSelectOption<T>> _filterOptions<T>(
  List<AppSelectOption<T>> options,
  String query,
) {
  final q = _searchKey(query);
  if (q.isEmpty) return options;
  final ranked = <(int, int, AppSelectOption<T>)>[];
  for (final (index, option) in options.indexed) {
    final name = _searchKey(option.label);
    final rank = name == q
        ? 0
        : name.startsWith(q)
        ? 1
        : name.split(' ').any((word) => word.startsWith(q))
        ? 2
        : name.contains(q)
        ? 3
        : -1;
    if (rank >= 0) ranked.add((rank, index, option));
  }
  ranked.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return <AppSelectOption<T>>[for (final r in ranked) r.$3];
}

class _SearchSelectBody<T> extends StatefulWidget {
  const _SearchSelectBody({required this.options, required this.selected});

  final List<AppSelectOption<T>> options;
  final T? selected;

  @override
  State<_SearchSelectBody<T>> createState() => _SearchSelectBodyState<T>();
}

class _SearchSelectBodyState<T> extends State<_SearchSelectBody<T>> {
  final TextEditingController _query = TextEditingController();
  late final ScrollController _scroll;

  static const double _row = 61;

  @override
  void initState() {
    super.initState();
    final at = widget.options.indexWhere((o) => o.value == widget.selected);
    _scroll = ScrollController(
      initialScrollOffset: at <= 2 ? 0 : (at - 2) * _row,
    );
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final shown = _filterOptions(widget.options, _query.text);
    final room =
        math.min(
          media.size.height * 0.85,
          media.size.height - media.viewInsets.bottom - media.padding.top - 16,
        ) -
        112 -
        media.padding.bottom;
    final height = math.max(180, room - 72);
    return SizedBox(
      height: height + 72,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s4,
              AppLayoutTokens.pageMargin,
              AppSpaceTokens.s12,
            ),
            child: SearchField(
              controller: _query,
              onChanged: (_) => setState(() {
                if (_scroll.hasClients) _scroll.jumpTo(0);
              }),
              hint: context.l10n.uiASearchHint,
              clearLabel: context.l10n.uiASearchHint,
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Text(
                      context.l10n.discoverEmptyTitle,
                      style: context.appType.body.copyWith(
                        color: context.appColors.textSecondary,
                      ),
                    ),
                  )
                : ListView.separated(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(
                      AppLayoutTokens.pageMargin,
                      0,
                      AppLayoutTokens.pageMargin,
                      AppLayoutTokens.pageMargin,
                    ),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpaceTokens.s8),
                    itemBuilder: (context, index) {
                      final option = shown[index];
                      return AppChoiceRow(
                        title: option.label,
                        detail: option.detail,
                        selected: option.value == widget.selected,
                        onChanged: (_) =>
                            Navigator.of(context).pop(option.value),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
