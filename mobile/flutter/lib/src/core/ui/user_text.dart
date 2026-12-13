import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';

/// The reading direction of what a person wrote, from its first strong
/// character (an English message in the Arabic app reads left to right, an
/// Arabic one in the English app right to left); null when the text has no
/// letters, so it follows the app.
TextDirection? contentDirection(String text) {
  if (Bidi.startsWithRtl(text)) return TextDirection.rtl;
  if (Bidi.startsWithLtr(text)) return TextDirection.ltr;
  return null;
}

/// [Text] for words a person wrote (a message, comment, caption, bio or
/// name): its direction comes from its own content, not from the app's
/// language, so punctuation lands on the right side of an English sentence
/// in the Arabic app and the other way round.
class UserText extends StatelessWidget {
  const UserText(
    this.data, {
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    super.key,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) => Text(
    data,
    textDirection: contentDirection(data),
    style: style,
    maxLines: maxLines,
    overflow: overflow,
    textAlign: textAlign,
    softWrap: softWrap,
  );
}
