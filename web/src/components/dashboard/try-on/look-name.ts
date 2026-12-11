const NAME_MAX = 60;

/**
 * The name a look goes by: the designer's title as it is, or, when the title
 * is the caption, its first sentence or clause cut at 60 characters.
 */
export function lookName(title: string): string {
  const text = title.trim();
  const end = text.search(/[.。!?！？\n]|\s[—–-]\s/u);
  const name = (end > 0 ? text.slice(0, end) : text).trim();
  const chars = [...name];
  return chars.length > NAME_MAX
    ? `${chars
        .slice(0, NAME_MAX - 1)
        .join("")
        .trimEnd()}…`
    : name;
}
