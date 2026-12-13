import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Code Box` state axis (63:520).
enum AppCodeBoxState { empty, hover, focus, filled, error, disabled }

/// AppCodeBox — the Figma `Code Box` (63:520): one 56 px digit cell in the
/// Display Bold figure style. Focus draws the accent caret.
class AppCodeBox extends StatelessWidget {
  const AppCodeBox({
    this.value = '',
    this.state = AppCodeBoxState.empty,
    super.key,
  });

  final String value;
  final AppCodeBoxState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final (Color fill, Color border, double width) = switch (state) {
      AppCodeBoxState.disabled => (colors.bgRaised, colors.lineStrong, 1),
      AppCodeBoxState.error => (colors.bgSurface, colors.stateDanger, 1.5),
      AppCodeBoxState.focus => (colors.bgSurface, colors.focusRing, 2),
      AppCodeBoxState.hover => (colors.bgSurface, colors.textSecondary, 1),
      AppCodeBoxState.empty ||
      AppCodeBoxState.filled => (colors.bgSurface, colors.lineStrong, 1),
    };

    return Opacity(
      opacity: state == AppCodeBoxState.disabled ? 0.4 : 1,
      child: Container(
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(radii.md),
          border: Border.all(color: border, width: width),
        ),
        child: state == AppCodeBoxState.focus && value.isEmpty
            ? Container(
                width: 2,
                height: 28,
                decoration: BoxDecoration(
                  color: colors.accentDefault,
                  borderRadius: BorderRadius.circular(AppRadiusTokens.full),
                ),
              )
            : Text(
                value,
                style: typography.title.copyWith(color: colors.textPrimary),
              ),
      ),
    );
  }
}

/// AppCodeInput — the Figma `Code Input` (63:583): a [label], [length]
/// [AppCodeBox] cells and a helper line, backed by one real text field so
/// the keyboard, paste and one-time-code autofill all work. [errorText]
/// replaces [helperText] and draws the Error state.
class AppCodeInput extends StatefulWidget {
  const AppCodeInput({
    required this.label,
    this.length = 6,
    this.controller,
    this.focusNode,
    this.helperText,
    this.errorText,
    this.enabled = true,
    this.autofocus = false,
    this.onChanged,
    this.onCompleted,
    super.key,
  }) : assert(length > 0, 'length must be positive');

  final String label;
  final int length;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? helperText;
  final String? errorText;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  /// Called once with the full code when [length] digits are entered.
  final ValueChanged<String>? onCompleted;

  @override
  State<AppCodeInput> createState() => _AppCodeInputState();
}

class _AppCodeInputState extends State<AppCodeInput> {
  TextEditingController? _ownController;
  FocusNode? _ownFocus;
  bool _hovered = false;

  TextEditingController get _controller =>
      widget.controller ?? (_ownController ??= TextEditingController());
  FocusNode get _focus =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'AppCodeInput'));

  @override
  void initState() {
    super.initState();
    _controller.addListener(_rebuild);
    _focus.addListener(_rebuild);
  }

  @override
  void didUpdateWidget(AppCodeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownController)?.removeListener(_rebuild);
      _controller.addListener(_rebuild);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownFocus)?.removeListener(_rebuild);
      _focus.addListener(_rebuild);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_rebuild);
    _focus.removeListener(_rebuild);
    _ownController?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _onChanged(String value) {
    widget.onChanged?.call(value);
    if (value.length == widget.length) widget.onCompleted?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    final value = _controller.text;
    final error = widget.errorText != null;
    final helper = widget.errorText ?? widget.helperText;
    final focused = _focus.hasFocus && widget.enabled;
    final caretIndex = value.length.clamp(0, widget.length - 1);

    AppCodeBoxState stateFor(int index) {
      if (!widget.enabled) return AppCodeBoxState.disabled;
      if (error) return AppCodeBoxState.error;
      if (focused && index == caretIndex) return AppCodeBoxState.focus;
      if (index < value.length) return AppCodeBoxState.filled;
      if (_hovered) return AppCodeBoxState.hover;
      return AppCodeBoxState.empty;
    }

    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.text
          : SystemMouseCursors.forbidden,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            widget.label,
            style: typography.label.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Stack(
            children: <Widget>[
              Row(
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  for (var i = 0; i < widget.length; i++)
                    Expanded(
                      child: AppCodeBox(
                        value: i < value.length ? value[i] : '',
                        state: stateFor(i),
                      ),
                    ),
                ],
              ),
              // The real field sits invisibly over the cells and takes the
              // tap, the keyboard and autofill.
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    // hint-exempt: the cells above show the code
                    controller: _controller,
                    focusNode: _focus,
                    enabled: widget.enabled,
                    autofocus: widget.autofocus,
                    maxLength: widget.length,
                    keyboardType: TextInputType.number,
                    autofillHints: const <String>[AutofillHints.oneTimeCode],
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    showCursor: false,
                    enableInteractiveSelection: false,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                    ),
                    onChanged: _onChanged,
                  ),
                ),
              ),
            ],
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
      ),
    );
  }
}
