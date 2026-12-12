const NAME_MAX = 60;
const CLAUSE_AFTER = 24;

/**
 * The name a look goes by: the designer's title as it is, or, when the title
 * is the caption, its first sentence or clause cut at 60 characters; a long
 * caption without a full stop is cut at its first comma past 24 characters.
 */
export function lookName(title: string): string {
  const text = title.trim();
  const end = text.search(/[.。!?！？\n]|\s[—–-]\s/u);
  const sentence = (end > 0 ? text.slice(0, end) : text).trim();
  const comma = sentence.indexOf(",", CLAUSE_AFTER);
  const name = (comma > 0 ? sentence.slice(0, comma) : sentence).trim();
  const chars = [...name];
  return chars.length > NAME_MAX
    ? `${chars
        .slice(0, NAME_MAX - 1)
        .join("")
        .trimEnd()}…`
    : name;
}
