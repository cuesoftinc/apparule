// Delete Conversation on a direct chat: the API keeps the thread, so it
// leaves this person's inbox for the session only, as in the phone app.
const KEY = "apparule:hidden-conversations";

function read(): string[] {
  if (typeof window === "undefined") return [];
  try {
    const raw = window.sessionStorage.getItem(KEY);
    const parsed: unknown = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed)
      ? parsed.filter((x): x is string => typeof x === "string")
      : [];
  } catch {
    return [];
  }
}

export function hideConversation(id: string): void {
  if (typeof window === "undefined") return;
  const ids = read();
  if (!ids.includes(id)) ids.push(id);
  try {
    window.sessionStorage.setItem(KEY, JSON.stringify(ids));
  } catch {
    // storage full or blocked: the thread simply stays listed
  }
}

export function hiddenConversations(): Set<string> {
  return new Set(read());
}
