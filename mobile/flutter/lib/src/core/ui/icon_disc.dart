import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// What the disc says: [accent] a tint with the accent glyph (a thing to
/// do or a success), [neutral] a raised fill with a quiet glyph, [danger] a
/// raised fill with a danger glyph (a failure).
enum IconDiscTone { accent, neutral, danger }

/// IconDisc — a filled circle of [size] holding one glyph, the leading mark
/// of an info row, a transaction, a receipt, a state message or a page lead.
/// The glyph grows with the disc: 16 in 28, 18 in 36, 20 in 40, 24 in 48,
/// 28 in 64.
class IconDisc extends StatelessWidget {
  const IconDisc({
    required IconData this.icon,
    this.size = 36,
    this.tone = IconDiscTone.accent,
    super.key,
  }) : symbol = null;

  /// A disc holding a short text mark (a currency symbol) in place of a
  /// glyph.
  const IconDisc.text(
    String this.symbol, {
    this.size = 36,
    this.tone = IconDiscTone.accent,
    super.key,
  }) : icon = null;

  final IconData? icon;
  final String? symbol;
  final double size;
  final IconDiscTone tone;

  static double _glyph(double size) => switch (size) {
    <= 28 => AppIconTokens.small,
    <= 36 => AppIconTokens.compact,
    <= 40 => AppIconTokens.sm,
    <= 48 => AppIconTokens.md,
    _ => AppIconTokens.lg,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final (fill, ink) = switch (tone) {
      IconDiscTone.accent => (colors.accentTint, colors.accentDefault),
      IconDiscTone.neutral => (colors.bgRaised, colors.textSecondary),
      IconDiscTone.danger => (colors.bgRaised, colors.stateDanger),
    };
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
        child: SizedBox.square(
          dimension: size,
          child: icon != null
              ? Icon(icon, size: _glyph(size), color: ink)
              : Center(
                  child: Text(
                    symbol!,
                    style: context.appType.bodyStrong.copyWith(color: ink),
                  ),
                ),
        ),
      ),
    );
  }
}
