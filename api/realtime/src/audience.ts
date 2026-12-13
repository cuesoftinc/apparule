import type { Config } from "./config";
import type { Logger } from "./log";

/** What api/realtime asks api/common: it holds no database and decides nothing itself. */
export interface Audience {
  /** Who else may see `account` typing in a conversation. */
  others(conversation: string, account: string): Promise<string[]>;
  /** What `account` may do in a live room (the room's own gate: blocks, a suspended host, live status, tickets, mute). Nothing when common says no or cannot be reached. */
  access(live: string, account: string): Promise<RoomAccess>;
  /** Forgets every cached answer about the account (a recheck or a goodbye reached it) and bumps its epoch. */
  invalidate(account: string): void;
  /** Changes whenever the account is invalidated: an answer asked for before a change is stale. */
  epoch(account: string): number;
}

export interface RoomAccess {
  /** May join the room and read its frames. */
  allowed: boolean;
  /** May also send hearts. */
  hearts: boolean;
  reason?: string;
}

export const NO_ACCESS: RoomAccess = { allowed: false, hearts: false };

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
/** A room answer that lets someone in is trusted only this long, so a block or a mute shows up quickly. */
const ACCESS_ALLOW_TTL_MS = 5_000;
const NEGATIVE_TTL_MS = 5_000;
const MAX_INFLIGHT = 20;

/** common's internal routes for api/realtime, with a short cache so a typist or a joiner costs one call every 30 seconds. */
export class CommonAudience implements Audience {
  private readonly cache = new Map<string, { value: unknown; until: number }>();
  private inflight = 0;
  private readonly epochs = new Map<string, number>();

  constructor(
    private readonly baseUrl: string,
    private readonly token: TokenSource,
    private readonly log: Logger,
    private readonly fetcher: typeof fetch = fetch,
    private readonly now: () => number = Date.now,
  ) {}

  /** POSTs one internal route; undefined when common refuses, fails or is too busy. */
  private async ask(
    route: string,
    body: Record<string, string>,
  ): Promise<Record<string, unknown> | undefined> {
    if (this.inflight >= MAX_INFLIGHT) return undefined;
    this.inflight++;
    try {
      const bearer = await this.token(this.baseUrl);
      const res = await this.fetcher(`${this.baseUrl}${route}`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(bearer ? { Authorization: `Bearer ${bearer}` } : {}),
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(3_000),
      });
      if (!res.ok) {
        this.log.warn("common refused a lookup", { route, status: res.status });
        return undefined;
      }
      return (await res.json()) as Record<string, unknown>;
    } catch (err) {
      this.log.warn("common lookup failed", { route, error: String(err) });
      return undefined;
    } finally {
      this.inflight--;
    }
  }

  private remember(key: string, value: unknown, good: boolean) {
    if (this.cache.size > 5_000) this.cache.clear();
    this.cache.set(key, {
      value,
      until: this.now() + (good ? POSITIVE_TTL_MS : NEGATIVE_TTL_MS),
    });
  }

  async others(conversation: string, account: string): Promise<string[]> {
    const key = `typing|${conversation}|${account}`;
    const hit = this.cache.get(key);
    if (hit && hit.until > this.now()) return hit.value as string[];
    const body = await this.ask("/internal/realtime/audience", {
      conversation_id: conversation,
      account_id: account,
    });
    if (!body) return [];
    const accounts = Array.isArray(body.accounts)
      ? body.accounts.filter((a): a is string => typeof a === "string")
      : [];
    this.remember(key, accounts, accounts.length > 0);
    return accounts;
  }

  async access(live: string, account: string): Promise<RoomAccess> {
    const key = `live|${live}|${account}`;
    const hit = this.cache.get(key);
    if (hit && hit.until > this.now()) return hit.value as RoomAccess;
    const started = this.epoch(account);
    const body = await this.ask("/internal/realtime/live-access", {
      live_id: live,
      account_id: account,
    });
    if (!body) return NO_ACCESS;
    const allowed = body.allowed === true;
    const result: RoomAccess = {
      allowed,
      hearts: allowed && body.hearts === true,
      ...(typeof body.reason === "string" ? { reason: body.reason } : {}),
    };
    // An answer to a question asked before the latest invalidate may predate a block: never kept.
    if (this.epoch(account) === started) {
      this.cache.set(key, {
        value: result,
        until: this.now() + (allowed ? ACCESS_ALLOW_TTL_MS : NEGATIVE_TTL_MS),
      });
    }
    return result;
  }

  epoch(account: string): number {
    return this.epochs.get(account) ?? 0;
  }

  invalidate(account: string) {
    this.epochs.set(account, this.epoch(account) + 1);
    for (const key of [...this.cache.keys()]) {
      if (key.endsWith(`|${account}`)) this.cache.delete(key);
    }
  }
}

/** Without COMMON_URL nothing can be checked, so typing is off and no live room opens (the apps poll). */
export const noAudience: Audience = {
  others: async () => [],
  access: async () => NO_ACCESS,
  invalidate: () => undefined,
  epoch: () => 0,
};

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
