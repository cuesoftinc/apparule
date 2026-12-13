import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SearchField — the Figma `Search Field` set (278:1432): a 48 px pill with
/// a magnifier, the query and, when set, a filter control (Inbox) or a
/// clear control once filled. States Default, Hover, Focus, Filled and
/// Disabled follow the pointer, focus, the text and [enabled].
class SearchField extends StatefulWidget {
  const SearchField({
    required this.controller,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.onFilter,
    this.filterLabel,
    this.clearLabel,
    this.enabled = true,
    this.focusNode,
    super.key,
  });

  final TextEditingController controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onFilter;
  final String? filterLabel;
  final String? clearLabel;
  final bool enabled;
  final FocusNode? focusNode;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.md);
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.text
          : SystemMouseCursors.forbidden,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => _focused = value),
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final filled = widget.controller.text.isNotEmpty;
            return Opacity(
              opacity: widget.enabled ? 1 : 0.4,
              child: Container(
                height: AppLayoutTokens.controlHeight,
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpaceTokens.s16,
                ),
                decoration: BoxDecoration(
                  color: _hovered ? colors.bgSurface : colors.bgRaised,
                  borderRadius: radius,
                  border: Border.all(
                    color: _focused ? colors.focusRing : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      AppIcons.search,
                      size: AppIconTokens.md,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: AppSpaceTokens.s12),
                    Expanded(
                      child: TextField(
                        controller: widget.controller,
                        focusNode: widget.focusNode,
                        enabled: widget.enabled,
                        onChanged: widget.onChanged,
                        onSubmitted: widget.onSubmitted,
                        textInputAction: TextInputAction.search,
                        style: type.body.copyWith(color: colors.textPrimary),
                        cursorColor: colors.accentDefault,
                        decoration: InputDecoration(
                          isCollapsed: true,
                          border: InputBorder.none,
                          hintText: widget.hint ?? context.l10n.uiASearchHint,
                          hintStyle: type.body.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (filled)
                      AppTapArea(
                        onPressed: widget.enabled
                            ? () {
                                widget.controller.clear();
                                widget.onChanged?.call('');
                              }
                            : null,
                        radius: radius,
                        semanticLabel:
                            widget.clearLabel ?? context.l10n.uiASearchClear,
                        dim: false,
                        builder: (context, state) => SizedBox.square(
                          dimension: AppLayoutTokens.touchTarget,
                          child: Icon(
                            AppIcons.close,
                            size: AppIconTokens.compact,
                            color: colors.textSecondary,
                          ),
                        ),
                      )
                    else if (widget.onFilter != null)
                      AppTapArea(
                        onPressed: widget.enabled ? widget.onFilter : null,
                        radius: radius,
                        semanticLabel:
                            widget.filterLabel ?? context.l10n.uiASearchFilter,
                        dim: false,
                        builder: (context, state) => SizedBox.square(
                          dimension: AppLayoutTokens.touchTarget,
                          child: Icon(
                            AppIcons.filter,
                            size: AppIconTokens.sm,
                            color: colors.textPrimary,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: AppSpaceTokens.s12),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
