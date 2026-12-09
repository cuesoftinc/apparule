import type { Config } from "./config";
import type { Logger } from "./log";

/** Who else may see `account` typing in a conversation (api/common decides; this service holds no database). */
export interface Audience {
  others(conversation: string, account: string): Promise<string[]>;
}

export type TokenSource = (audience: string) => Promise<string>;

const METADATA_IDENTITY =
  "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity";

const jwtExpiry = (token: string): number => {
  try {
    const body = JSON.parse(
      Buffer.from(token.split(".")[1] ?? "", "base64url").toString("utf8"),
    ) as { exp?: number };
    return typeof body.exp === "number" ? body.exp * 1000 : 0;
  } catch {
    return 0;
  }
};

/** The service account's Google ID token for common's URL, cached until shortly before it expires. */
export const metadataTokens = (fetcher: typeof fetch = fetch): TokenSource => {
  const cache = new Map<string, { token: string; until: number }>();
  return async (audience) => {
    const hit = cache.get(audience);
    if (hit && hit.until > Date.now()) return hit.token;
    const res = await fetcher(
      `${METADATA_IDENTITY}?audience=${encodeURIComponent(audience)}`,
      {
        headers: { "Metadata-Flavor": "Google" },
        signal: AbortSignal.timeout(5_000),
      },
    );
    if (!res.ok) throw new Error(`id token: status ${res.status}`);
    const token = (await res.text()).trim();
    cache.set(audience, { token, until: jwtExpiry(token) - 5 * 60_000 });
    return token;
  };
};

const POSITIVE_TTL_MS = 30_000;
const NEGATIVE_TTL_MS = 5_000;
const MAX_INFLIGHT = 20;

/** POST /internal/realtime/audience on api/common, with a short cache so a typist costs one call every 30 seconds. */
export class CommonAudience implements Audience {
  private readonly cache = new Map<
    string,
    { accounts: string[]; until: number }
  >();
  private inflight = 0;

  constructor(
    private readonly baseUrl: string,
    private readonly token: TokenSource,
    private readonly log: Logger,
    private readonly fetcher: typeof fetch = fetch,
    private readonly now: () => number = Date.now,
  ) {}

  async others(conversation: string, account: string): Promise<string[]> {
    const key = `${conversation}|${account}`;
    const hit = this.cache.get(key);
    if (hit && hit.until > this.now()) return hit.accounts;
    if (this.inflight >= MAX_INFLIGHT) return [];
    this.inflight++;
    try {
      const bearer = await this.token(this.baseUrl);
      const res = await this.fetcher(
        `${this.baseUrl}/internal/realtime/audience`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            ...(bearer ? { Authorization: `Bearer ${bearer}` } : {}),
          },
          body: JSON.stringify({
            conversation_id: conversation,
            account_id: account,
          }),
          signal: AbortSignal.timeout(3_000),
        },
      );
      if (!res.ok) {
        this.log.warn("audience lookup refused", { status: res.status });
        return [];
      }
      const body = (await res.json()) as { accounts?: unknown };
      const accounts = Array.isArray(body.accounts)
        ? body.accounts.filter((a): a is string => typeof a === "string")
        : [];
      if (this.cache.size > 5_000) this.cache.clear();
      this.cache.set(key, {
        accounts,
        until:
          this.now() +
          (accounts.length > 0 ? POSITIVE_TTL_MS : NEGATIVE_TTL_MS),
      });
      return accounts;
    } catch (err) {
      this.log.warn("audience lookup failed", { error: String(err) });
      return [];
    } finally {
      this.inflight--;
    }
  }
}

export const noAudience: Audience = { others: async () => [] };

export const audienceFor = (
  cfg: Pick<Config, "commonUrl" | "commonBearer" | "onCloudRun">,
  log: Logger,
): Audience => {
  if (!cfg.commonUrl) return noAudience;
  const token: TokenSource = cfg.onCloudRun
    ? metadataTokens()
    : async () => cfg.commonBearer;
  return new CommonAudience(cfg.commonUrl, token, log);
};
