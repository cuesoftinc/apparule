// The id the browser puts on every API call as X-Request-Id. The API keeps an
// id of at most 64 characters and echoes it, the proxy forwards it both ways,
// and every API log line carries it, so a failure reported from the browser
// joins its server-side lines even when no response came back.
const MAX_LENGTH = 64;

export function newRequestId(): string {
  const c = globalThis.crypto;
  if (c && typeof c.randomUUID === "function") return c.randomUUID();
  const bytes = new Uint8Array(16);
  if (c && typeof c.getRandomValues === "function") c.getRandomValues(bytes);
  else for (let i = 0; i < bytes.length; i++) bytes[i] = Math.random() * 256;
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

/** The id the server answered with, else the one that was sent; an id the API would drop (over 64 characters) is not trusted. */
export function responseRequestId(
  res: { headers: Headers } | null,
  sent: string,
): string {
  const echoed = res?.headers.get("x-request-id")?.trim();
  return echoed && echoed.length <= MAX_LENGTH ? echoed : sent;
}
