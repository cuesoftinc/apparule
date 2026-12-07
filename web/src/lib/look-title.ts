// A tagged look is named by the start of its caption (as the phone does).
export function lookTitle(caption: string): string {
  const text = caption.trim();
  return text.length > 24 ? `${text.slice(0, 24).trim()}…` : text;
}
