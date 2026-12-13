// The real API keys a session on the account id, so a rename never signs the
// caller out; the mock's actor is a username, so it follows renames here.
const renamesKey = Symbol.for("apparule.mock-renames");
type GlobalWithRenames = typeof globalThis & {
  [renamesKey]?: Map<string, string>;
};

function renames(): Map<string, string> {
  const g = globalThis as GlobalWithRenames;
  if (!g[renamesKey]) g[renamesKey] = new Map();
  return g[renamesKey];
}

/** The username an actor header names now, after any renames. */
export function currentUsername(username: string): string {
  const map = renames();
  const seen = new Set<string>();
  let name = username;
  while (map.has(name) && !seen.has(name)) {
    seen.add(name);
    name = map.get(name)!;
  }
  return name;
}

/** `to` is an account's name again, so it no longer forwards anywhere. */
export function recordRename(from: string, to: string) {
  const map = renames();
  map.delete(to);
  map.set(from, to);
}

export function clearRenames() {
  renames().clear();
}
