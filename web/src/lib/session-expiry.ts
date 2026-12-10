// A session that ended under a signed-in visitor (the API answered
// token_expired or unauthenticated): the shell sends them to sign-in, which
// returns to the page they were on (flows/auth.md §2).
let returnTo: string | null = null;

/** Remember the page to come back to; the next sign-in redirect uses it once. */
export function rememberExpiredReturn(path: string): void {
  returnTo = path;
}

/** Where the sign-in redirect goes: /signin, carrying the page of an ended session. */
export function takeSignInLocation(): string {
  const path = returnTo;
  returnTo = null;
  return path ? `/signin?next=${encodeURIComponent(path)}` : "/signin";
}
