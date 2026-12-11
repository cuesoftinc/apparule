import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/tokens/type_tokens.dart';

/// The 64 px icon disc and the 44 px button of a `StateMessage`.
const double _disc = 64;
const double _button = 44;

/// The height a `StateMessage` takes: 32 px above and below, the disc, a
/// Heading title line, [bodyLines] Body lines and a button when [action],
/// 12 px between the parts, all from the type and space tokens.
double stateMessageHeight({required int bodyLines, bool action = true}) {
  final heading =
      AppTypeTokens.heading.fontSize! * AppTypeTokens.heading.height!;
  final bodyLine = AppTypeTokens.body.fontSize! * AppTypeTokens.body.height!;
  return 2 * AppSpaceTokens.s32 +
      _disc +
      AppSpaceTokens.s12 +
      heading +
      (bodyLines > 0 ? AppSpaceTokens.s12 + bodyLines * bodyLine : 0) +
      (action ? AppSpaceTokens.s12 + _button : 0);
}
