// Work a signed-out session would lose (flows/auth.md §2): a screen that holds
// some registers it while it does, with an optional way to keep what it can.
const entries = new Map<string, { save?: () => void }>();

/** Register unsaved work under a key; call the result to unregister it. */
export function registerUnsavedWork(
  key: string,
  save?: () => void,
): () => void {
  const entry = { save };
  entries.set(key, entry);
  return () => {
    if (entries.get(key) === entry) entries.delete(key);
  };
}

export function hasUnsavedWork(): boolean {
  return entries.size > 0;
}

/** Keep whatever each screen can keep locally. */
export function saveUnsavedWork(): void {
  for (const { save } of entries.values()) save?.();
}
