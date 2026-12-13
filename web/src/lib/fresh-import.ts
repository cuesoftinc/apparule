// Lazy code from an earlier build is gone once a new one is deployed, so a
// page opened before the deploy cannot load it: the architecture map fell
// back to its lists, a scene stayed empty. Every lazy import goes through
// here; when one fails the page reloads once onto the current build (the
// browser keeps the scroll), and a second failure inside a minute is thrown
// to the caller's own fallback instead of reloading again.
const KEY = "fresh-import-reload";
const WINDOW_MS = 60_000;

export async function freshImport<T>(load: () => Promise<T>): Promise<T> {
  try {
    return await load();
  } catch (error) {
    if (typeof window === "undefined") throw error;
    let last = 0;
    try {
      last = Number(window.sessionStorage.getItem(KEY) ?? 0);
      if (Date.now() - last > WINDOW_MS) {
        window.sessionStorage.setItem(KEY, String(Date.now()));
        window.location.reload();
        return new Promise<T>(() => {});
      }
    } catch {
      // no session storage: fall through to the caller's fallback
    }
    throw error;
  }
}
