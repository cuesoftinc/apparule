import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The one field height: boxed text fields and selects share it.
const double kFieldMinHeight = 48;

/// AppTextField — the one text field: a label, a 48 px box with the
/// medium radius (or, with [underline], the iPad forms' flat field on a
/// hairline), an optional unit suffix and a helper line. States Default
/// / Hover / Focus / Filled / Error / Disabled are runtime state: hover follows the pointer,
/// focus follows the focus node, Filled is a non-empty value, Error is a
/// non-null [errorText] (which replaces [helperText]) and Disabled is
/// `enabled: false`.
class AppTextField extends StatefulWidget {
  const AppTextField({
    this.label,
    this.controller,
    this.focusNode,
    this.hintText,
    this.helperText,
    this.errorText,
    this.invalid = false,
    this.unit,
    this.unitLeading = false,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.minLines,
    this.expands = false,
    this.underline = false,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.scrollPadding,
    super.key,
  });

  final String? label;
  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// Placeholder shown while the field is empty.
  final String? hintText;
  final String? helperText;

  /// Replaces [helperText] and draws the Error state.
  final String? errorText;

  /// Draws the Error state without a helper line (a row of fields sharing one
  /// message).
  final bool invalid;

  /// Unit suffix (Figma `showUnit`), for example `in`.
  final String? unit;

  /// Draws [unit] before the value (a currency symbol) instead of after it.
  final bool unitLeading;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final bool autofocus;
  final int maxLines;

  /// The fewest lines shown; the field grows to [maxLines] as it fills.
  final int? minLines;

  /// Fills the height its parent gives it (the composer's caption).
  final bool expands;

  /// The flat iPad field: no box, a hairline under the value.
  final bool underline;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// The room kept around the field when the keyboard scrolls it into view;
  /// the bar over the screen's foot by default.
  final EdgeInsets? scrollPadding;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  FocusNode? _ownFocus;
  bool _hovered = false;
  bool _focused = false;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'AppTextField'));

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(AppTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownFocus)?.removeListener(_onFocus);
      _focusNode.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocus);
    _ownFocus?.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    final disabled = !widget.enabled;
    final error = widget.errorText != null || widget.invalid;
    final focused = _focused && !disabled;
    final hovered = _hovered && !disabled && !focused;

    final Color borderColor;
    final double borderWidth;
    if (disabled) {
      borderColor = colors.lineHairline;
      borderWidth = 1;
    } else if (error) {
      borderColor = colors.stateDanger;
      borderWidth = 1.5;
    } else if (focused) {
      borderColor = colors.focusRing;
      borderWidth = 2;
    } else {
      borderColor = hovered ? colors.textSecondary : colors.lineStrong;
      borderWidth = 1;
    }

    final multiline = widget.maxLines != 1 || widget.expands;
    final helper = widget.errorText ?? widget.helperText;

    final field = Container(
      constraints: const BoxConstraints(minHeight: kFieldMinHeight),
      padding: EdgeInsets.symmetric(
        horizontal: widget.underline ? 0 : AppSpaceTokens.s16,
        vertical: multiline && !widget.underline ? AppSpaceTokens.s12 : 0,
      ),
      decoration: widget.underline
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: borderColor == colors.lineStrong
                      ? colors.lineHairline
                      : borderColor,
                  width: borderWidth,
                ),
              ),
            )
          : BoxDecoration(
              color: colors.bgSurface,
              borderRadius: BorderRadius.circular(context.appRadii.md),
              border: Border.all(color: borderColor, width: borderWidth),
            ),
      child: Row(
        children: <Widget>[
          if (widget.unit != null && widget.unitLeading) ...<Widget>[
            Text(
              widget.unit!,
              style: typography.bodyStrong.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s8),
          ],
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              enabled: widget.enabled,
              readOnly: widget.readOnly,
              obscureText: widget.obscureText,
              autofocus: widget.autofocus,
              minLines: widget.obscureText || widget.expands
                  ? null
                  : widget.minLines,
              maxLines: widget.obscureText
                  ? 1
                  : widget.expands
                  ? null
                  : widget.maxLines,
              expands: widget.expands,
              textAlignVertical: widget.expands ? TextAlignVertical.top : null,
              maxLength: widget.maxLength,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              textCapitalization: widget.textCapitalization,
              scrollPadding: widget.scrollPadding ?? const EdgeInsets.all(20),
              autofillHints: widget.autofillHints,
              inputFormatters: widget.inputFormatters,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              cursorColor: colors.accentDefault,
              style: typography.body.copyWith(
                color: disabled ? colors.textSecondary : colors.textPrimary,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                counterText: '',
                hintText: widget.hintText,
                hintStyle: typography.body.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
          if (widget.unit != null && !widget.unitLeading) ...<Widget>[
            const SizedBox(width: AppSpaceTokens.s8),
            Text(
              widget.unit!,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.forbidden : SystemMouseCursors.text,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Opacity(
        opacity: disabled ? 0.4 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: widget.expands ? MainAxisSize.max : MainAxisSize.min,
          children: <Widget>[
            if (widget.label != null) ...<Widget>[
              Text(
                widget.label!,
                style: typography.label.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: AppSpaceTokens.s8),
            ],
            if (widget.expands) Expanded(child: field) else field,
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
        ),
      ),
    );
  }
}
