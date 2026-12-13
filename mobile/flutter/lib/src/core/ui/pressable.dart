import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `State` axis (Default / Hover / Pressed / Focus / Disabled) as
/// runtime state. Every tappable component reads one of these from
/// [AppPressable] and draws the matching state layer, focus ring and dim.
@immutable
class AppControlState {
  const AppControlState({
    this.enabled = true,
    this.hovered = false,
    this.pressed = false,
    this.focused = false,
  });

  final bool enabled;
  final bool hovered;
  final bool pressed;

  /// Keyboard focus only (the focus ring is a focus-visible ring).
  final bool focused;

  bool get disabled => !enabled;

  @override
  bool operator ==(Object other) =>
      other is AppControlState &&
      other.enabled == enabled &&
      other.hovered == hovered &&
      other.pressed == pressed &&
      other.focused == focused;

  @override
  int get hashCode => Object.hash(enabled, hovered, pressed, focused);
}

/// The one tappable primitive: pointer cursor (not-allowed when disabled),
/// hover, pressed and keyboard-focus tracking, activation by Enter or Space,
/// and button semantics. Components draw themselves in [builder].
class AppPressable extends StatefulWidget {
  const AppPressable({
    required this.builder,
    required this.onPressed,
    this.onLongPress,
    this.semanticLabel,
    this.selected,
    this.focusNode,
    this.autofocus = false,
    this.isButton = true,
    this.excludeSemantics = false,
    this.minSize = 0,
    super.key,
  });

  final Widget Function(BuildContext context, AppControlState state) builder;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  /// Accessible name; the child text is used when null.
  final String? semanticLabel;

  /// Selected semantics for toggles (chips, tabs, segments).
  final bool? selected;
  final FocusNode? focusNode;
  final bool autofocus;

  /// False when the caller supplies its own role (checkbox, radio).
  final bool isButton;

  /// Replace the child's semantics with [semanticLabel].
  final bool excludeSemantics;

  /// The least tap area, centred on the drawing: a text link passes 44 so its
  /// target is 44 high while the text keeps its size. Zero leaves the drawing's
  /// own size.
  final double minSize;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _setHovered(bool value) {
    if (_hovered != value) setState(() => _hovered = value);
  }

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  void _setFocused(bool value) {
    if (_focused != value) setState(() => _focused = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final state = AppControlState(
      enabled: enabled,
      hovered: enabled && _hovered,
      pressed: enabled && _pressed,
      focused: enabled && _focused,
    );
    Widget child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _setPressed(true) : null,
      onTapUp: enabled ? (_) => _setPressed(false) : null,
      onTapCancel: enabled ? () => _setPressed(false) : null,
      onTap: widget.onPressed,
      onLongPress: enabled ? widget.onLongPress : null,
      child: widget.minSize > 0
          ? ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: widget.minSize,
                minHeight: widget.minSize,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: widget.builder(context, state),
              ),
            )
          : widget.builder(context, state),
    );
    child = FocusableActionDetector(
      enabled: enabled,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.forbidden,
      onShowHoverHighlight: _setHovered,
      onShowFocusHighlight: _setFocused,
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: child,
    );
    final semantic = Semantics(
      container: true,
      button: widget.isButton,
      enabled: enabled,
      focusable: enabled,
      focused: state.focused,
      selected: widget.selected,
      label: widget.semanticLabel,
      excludeSemantics: widget.excludeSemantics,
      onTap: widget.onPressed,
      child: child,
    );
    // Without its own label the control takes the text drawn inside it as its
    // name, one node, instead of an unnamed button beside loose text.
    return widget.semanticLabel == null
        ? MergeSemantics(child: semantic)
        : semantic;
  }
}

/// Disabled cells render the default chrome at 40% (Figma: opacity-40).
Widget appDim(AppControlState state, Widget child) =>
    state.enabled ? child : Opacity(opacity: 0.4, child: child);

/// The Figma `State Layer` and `Focus Ring` nodes as positioned Stack
/// children: an overlay tint while hovered or pressed and a 2 px focus ring
/// while focused. The Stack must use `clipBehavior: Clip.none`; the insets
/// reproduce the master's negative insets over a border.
List<Widget> appControlOverlays(
  BuildContext context,
  AppControlState state, {
  required BorderRadiusGeometry radius,
  double layerInset = 0,
  double ringInset = 0,
  Color? hoverColor,
  Color? pressedColor,
}) {
  final colors = Theme.of(context).extension<AppColors>()!;
  final motion = Theme.of(context).extension<AppMotion>()!;
  final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final layerColor = state.pressed
      ? (pressedColor ?? colors.overlayPressed)
      : state.hovered
      ? (hoverColor ?? colors.overlayHover)
      : null;
  return <Widget>[
    if (layerColor != null)
      Positioned(
        left: -layerInset,
        top: -layerInset,
        right: -layerInset,
        bottom: -layerInset,
        child: IgnorePointer(
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : motion.fast,
            curve: motion.standardEasing,
            decoration: BoxDecoration(color: layerColor, borderRadius: radius),
          ),
        ),
      ),
    if (state.focused)
      Positioned(
        left: -ringInset,
        top: -ringInset,
        right: -ringInset,
        bottom: -ringInset,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: colors.focusRing, width: 2),
              borderRadius: radius,
            ),
          ),
        ),
      ),
  ];
}
