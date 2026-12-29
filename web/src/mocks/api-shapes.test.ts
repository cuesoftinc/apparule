// @vitest-environment node
// Every GET the mock serves answers in the real API's shape: the 200 schema of
// that route in docs/api/openapi.yaml, with the Go structs of
// api/common/internal/{model,ads,shipping} as the second witness for fields the document
// leaves out (scripts/api-shapes.mjs). A key the API does not send, a key it
// always sends and the mock leaves out, or a value of the wrong kind fails
// here, so a web reader written against the mock cannot read a field the API
// never sends (the Story viewer read media_url while the API sends media.url).
// Each GET route is in ROUTES (how to call it) or UNCHECKED (why not); a new
// mock route fails until it is one or the other.
import { readdirSync, statSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import {
  afterEach,
  beforeAll,
  beforeEach,
  describe,
  expect,
  it,
  vi,
} from "vitest";
import {
  GO_PACKAGES,
  loadGoStructs,
  loadSpec,
  matchPath,
  responseSchema,
  validate,
} from "../../scripts/api-shapes.mjs";
import { NOT_SENT } from "../../scripts/check-api-shapes.mjs";
import { resetReelsStore } from "./reels-store";
import { resetStore } from "./store";

const REPO = resolve(__dirname, "../../..");
const MOCK_DIR = resolve(__dirname, "../app/api/mock");
const spec = loadSpec(join(REPO, "docs/api/openapi.yaml"));
const go = loadGoStructs(
  GO_PACKAGES.map((d) => join(REPO, "api/common/internal", d)),
);

/**
 * A field a web reader reads that the API does not send yet is listed, with
 * why, in check-api-shapes NOT_SENT (the reported API gaps); the mock may keep
 * sending it so the screen that reads it can be built and tested.
 */
/**
 * The mock answers in the API's own type names; NOT_SENT names the reader's.
 * Each key here is an exact API-type field the mock may still send, mapped to
 * the reported gap (NOT_SENT) a reader of it depends on.
 */
const MOCK_GAPS: Record<string, keyof typeof NOT_SENT> = {
  "FeedItem.fits_you": "Post.fits_you",
  "ModelCard.cover_url": "ModelSummary.cover_url",
  "ReportPreview.author_display_name":
    "Report.subject_preview.author_display_name",
  "ReportPreview.author_city": "Report.subject_preview.author_city",
  "ReportPreview.author_prior_actions":
    "Report.subject_preview.author_prior_actions",
  "ReportPreview.subject_title": "Report.subject_preview.subject_title",
  "ReportPreview.price_cents": "Report.subject_preview.price_cents",
  "ReportPreview.currency": "Report.subject_preview.currency",
  "ReportPreview.fits_you": "Report.subject_preview.fits_you",
};
const knownGap = (finding: string) => {
  // The whole type-qualified key must be a reported gap, never a bare field
  // name: a stray `email` or `currency` on any other type still fails.
  const m = /: the API does not send it \[(.+)\]$/.exec(finding);
  return (
    m !== null &&
    m[1]!.split(" | ").some((k) => k in NOT_SENT || k in MOCK_GAPS)
  );
};

describe("mock gaps", () => {
  it("each names a gap the readers still report", () => {
    for (const [key, gap] of Object.entries(MOCK_GAPS))
      expect(NOT_SENT, `${key} -> ${gap}`).toHaveProperty([gap]);
  });
  it("a bare field name that is a gap elsewhere is not let through", () => {
    expect(
      knownGap(
        "GET /x.items[0].currency: the API does not send it [Profile.currency]",
      ),
    ).toBe(false);
    expect(
      knownGap(
        "GET /x.items[0].currency: the API does not send it [ReportPreview.currency]",
      ),
    ).toBe(true);
  });
});

type Handler = (request: Request, ctx: unknown) => Promise<Response>;
type Lookup = (path: string, actor?: string) => Promise<unknown>;
interface Call {
  /** Path segment values ([id] -> id), fixed or read from another answer; `_actor` there overrides the actor. */
  params?:
    Record<string, string> | ((get: Lookup) => Promise<Record<string, string>>);
  /** x-mock-actor; kiki.adeyemi (a client) when absent. */
  actor?: string;
  query?: string;
}

const DESIGNER = "amara.designs";
const STAFF = "mod.sarah";
const firstId = async (get: Lookup, path: string, actor?: string) => {
  const body = (await get(path, actor)) as { items?: { id: string }[] };
  const id = body.items?.[0]?.id;
  if (!id) throw new Error(`${path} listed nothing to read`);
  return id;
};

/** How each GET mock route is called; keys are the route folders under src/app/api/mock. */
const ROUTES: Record<string, Call> = {
  "v1/ads/campaigns": { actor: DESIGNER },
  "v1/ads/campaigns/[id]": {
    actor: DESIGNER,
    params: async (get) => ({
      id: await firstId(get, "/v1/ads/campaigns", DESIGNER),
    }),
  },
  "v1/ads/campaigns/[id]/report": {
    actor: DESIGNER,
    params: async (get) => ({
      id: await firstId(get, "/v1/ads/campaigns", DESIGNER),
    }),
  },
  "v1/ads/rate-card": { actor: DESIGNER },
  "v1/ads/receipts": { actor: DESIGNER },
  "v1/blocks": {},
  "v1/capabilities": {},
  "v1/consent": {},
  "v1/conversations/[id]": {
    params: async (get) => ({ id: await firstId(get, "/v1/inbox") }),
  },
  "v1/conversations/[id]/messages": {
    params: async (get) => ({ id: await firstId(get, "/v1/inbox") }),
  },
  "v1/countries": {},
  "v1/designer/banks": { actor: DESIGNER, query: "country=NG" },
  "v1/designer/clients": { actor: DESIGNER },
  "v1/designer/clients/[id]": {
    actor: DESIGNER,
    params: async (get) => ({
      id: await firstId(get, "/v1/designer/clients", DESIGNER),
    }),
  },
  "v1/designer/cueprise-store": { actor: DESIGNER },
  "v1/designer/earnings": { actor: DESIGNER },
  "v1/designer/garment-sketches": { actor: DESIGNER },
  "v1/designers": {},
  "v1/designers/suggested": {},
  "v1/events": {},
  "v1/events/[id]": {
    params: async (get) => ({ id: await firstId(get, "/v1/events") }),
  },
  "v1/events/[id]/attendees": {
    actor: DESIGNER,
    params: async (get) => ({
      id: await firstId(get, "/v1/events?mine=true", DESIGNER),
    }),
  },
  "v1/events/[id]/invites": {
    actor: DESIGNER,
    params: async (get) => ({
      id: await firstId(get, "/v1/events?mine=true", DESIGNER),
    }),
  },
  "v1/events/[id]/sales": {
    actor: DESIGNER,
    params: async (get) => ({
      id: await firstId(get, "/v1/events?mine=true", DESIGNER),
    }),
  },
  "v1/events/[id]/ticket-tiers": {
    params: async (get) => ({ id: await firstId(get, "/v1/events") }),
  },
  "v1/explore": {},
  "v1/fashion-weeks": {},
  "v1/fashion-weeks/[slug]": {
    params: async (get) => {
      const body = (await get("/v1/fashion-weeks")) as {
        items: { slug: string }[];
      };
      return { slug: body.items[0]!.slug };
    },
  },
  "v1/feed": {},
  "v1/fx-rates": {},
  "v1/inbox": {},
  "v1/inbox/recipients": {},
  "v1/inbox/unread": {},
  "v1/live": {},
  "v1/live/[id]": { params: async (get) => ({ id: await liveId(get) }) },
  "v1/live/[id]/comments": {
    params: async (get) => ({ id: await liveId(get) }),
  },
  "v1/live/[id]/looks": { params: async (get) => ({ id: await liveId(get) }) },
  "v1/me": {},
  "v1/me/body": {},
  "v1/me/body/look": {},
  "v1/me/bookings": {},
  "v1/me/event-invites": {},
  "v1/me/measurement-shares": {},
  "v1/me/order-measurements": {},
  "v1/me/saved": {},
  "v1/me/sessions": {},
  "v1/me/ship-from": { actor: DESIGNER },
  "v1/me/tickets": {},
  "v1/me/try-on-consent": {},
  "v1/me/under-review": { actor: DESIGNER },
  "v1/models": {},
  "v1/moderation/disputes": { actor: STAFF },
  "v1/moderation/instance-requests": { actor: STAFF },
  "v1/moderation/money": { actor: STAFF },
  "v1/moderation/paused-designers": { actor: STAFF },
  "v1/moderation/queue": { actor: STAFF },
  "v1/notifications": {},
  "v1/posts/[id]": { params: { id: "post-ankara-gown" } },
  "v1/posts/[id]/comments": { params: { id: "post-ankara-gown" } },
  "v1/posts/[id]/reviews": { params: { id: "post-ankara-gown" } },
  "v1/profiles/[username]": { params: { username: DESIGNER } },
  "v1/profiles/[username]/followers": { params: { username: DESIGNER } },
  "v1/profiles/[username]/following": { params: { username: DESIGNER } },
  "v1/profiles/[username]/posts": { params: { username: DESIGNER } },
  "v1/profiles/[username]/reels": { params: { username: DESIGNER } },
  "v1/profiles/[username]/reposts": { params: { username: DESIGNER } },
  "v1/profiles/[username]/reviews": { params: { username: DESIGNER } },
  "v1/profiles/[username]/shop": { params: { username: DESIGNER } },
  "v1/profiles/[username]/stories": { params: { username: DESIGNER } },
  "v1/profiles/[username]/tagged": { params: { username: DESIGNER } },
  "v1/reels": {},
  "v1/reels/following": {},
  "v1/requests": {},
  "v1/requests/[id]": {
    params: async (get) => ({ id: await firstId(get, "/v1/requests") }),
  },
  "v1/requests/[id]/messages": {
    params: async (get) => ({ id: await firstId(get, "/v1/requests") }),
  },
  "v1/sessions/[id]": { params: { id: "sess-recent-scan" } },
  "v1/stories/[id]/viewers": {
    actor: DESIGNER,
    params: { id: "story-amara-1" },
  },
  "v1/ads/serves/[id]/why": {
    params: async (get) => {
      const body = (await get("/v1/stories/tray")) as {
        items: { sponsored?: { serve_id: string } }[];
      };
      const serve = body.items.find((i) => i.sponsored)?.sponsored?.serve_id;
      if (!serve) throw new Error("the tray served no ad");
      return { id: serve };
    },
  },
  "v1/instance-requests": {},
  "v1/me/measure/portrait": {},
  "v1/me/model-profile": {
    params: async (get) => ({ _actor: await modelName(get) }),
  },

  "v1/models/[username]": {
    params: async (get) => ({ username: await modelName(get) }),
  },
  "v1/models/[username]/tagged-posts": {
    params: async (get) => ({ username: await modelName(get) }),
  },
  "v1/moderation/requests/[id]": {
    actor: STAFF,
    params: async (get) => disputed(get),
  },
  "v1/moderation/requests/[id]/messages": {
    actor: STAFF,
    params: async (get) => disputed(get),
  },
  "v1/posts/[id]/try-on": { params: { id: "post-ankara-gown" } },
  "v1/shipping/garments": { actor: DESIGNER },
  "v1/staff/shipping-variance": { actor: STAFF },
  "v1/stories/tray": {},
};

/** A page of one Go struct, as service.page writes it ({items, next_cursor}). */
const goPage = (struct: string) => ({
  type: "object",
  required: ["items", "next_cursor"],
  properties: {
    items: { type: "array", items: { type: "object", "x-go": struct } },
    next_cursor: { type: ["string", "null"] },
  },
});

/**
 * Routes whose 200 answer openapi.yaml leaves out or gets wrong: the answer
 * the API's handler gives, read from the service's return type ("x-go" names
 * the Go struct the validator holds the mock to).
 */
const ANSWERS: Record<string, { schema: object; why: string }> = {
  "/api/v1/feed": {
    schema: goPage("FeedItem"),
    why: "service.Feed: model.Page[model.FeedItem]",
  },
  "/api/v1/explore": {
    schema: goPage("Post"),
    why: "service.Explore: model.Page[model.Post]",
  },
  "/api/v1/profiles/{username}": {
    schema: { type: "object", "x-go": "PublicProfile" },
    why: "service.Profile: *model.PublicProfile",
  },
  "/api/v1/profiles/{username}/posts": {
    schema: goPage("Post"),
    why: "service.ProfilePosts: page of []model.Post",
  },
  "/api/v1/posts/{id}/comments": {
    schema: goPage("Comment"),
    why: "service.Comments: page of []model.Comment",
  },
  "/api/v1/notifications": {
    schema: goPage("Notification"),
    why: "service.Notifications: page of []model.Notification",
  },
  "/api/v1/requests": {
    schema: goPage("Order"),
    why: "service.Orders: page of []model.Order",
  },
  "/api/v1/requests/{id}": {
    schema: { type: "object", "x-go": "Order" },
    why: "service.Order: *model.Order",
  },
  "/api/v1/me/sessions": {
    schema: goPage("Session"),
    why: "service.Sessions: page of []model.Session",
  },
  "/api/v1/consent": {
    schema: { type: "array", items: { type: "object", "x-go": "Consent" } },
    why: "service.Consent: []model.Consent",
  },
  "/api/v1/posts/{id}": {
    schema: {
      oneOf: [
        { $ref: "#/components/schemas/FeedItem" },
        { $ref: "#/components/schemas/Reel" },
      ],
    },
    why: "openapi.yaml says Reel; handler.Post answers a photo post as a Post (with its feed meta) and a Reel as a Reel (service/reels.go PostOrReel)",
  },
};

/** GET mock routes this test does not call, with the reason. */
const UNCHECKED: Record<string, string> = {
  "v1/[...rest]":
    "the press, buyer and wholesale catch-all (trade-store.ts); its paths are not routes of their own",
  "v1/me/export": "a file download, not a JSON answer",
  "v1/media/[id]": "the uploaded bytes, not a JSON answer",
  "v1/me/under-review/[id]": "the seed holds nothing under review to read",
  "v1/live/[id]/highlights":
    "host only, after the stream ends; the seed has no ended stream to read",
  "v1/live/[id]/summary":
    "host only, after the stream ends; the seed has no ended stream to read",
};

async function modelName(get: Lookup) {
  const body = (await get("/v1/models")) as {
    items: { username?: string; person?: { username: string } }[];
  };
  const first = body.items[0];
  const name = first?.username ?? first?.person?.username;
  if (!name) throw new Error("/v1/models listed nobody");
  return name;
}

/**
 * Routes whose 200 answer openapi.yaml does not describe (a description and no
 * schema), so there is nothing to hold the mock to. Documenting one moves it
 * into the check: this test then fails until the entry goes.
 */
const UNDOCUMENTED = new Set<string>([
  "v1/designer/clients",
  "v1/designer/cueprise-store",
  "v1/designer/earnings",
  "v1/instance-requests",
  "v1/me/ship-from",
  "v1/me/under-review",
  "v1/moderation/instance-requests",
  "v1/moderation/money",
  "v1/moderation/paused-designers",
  "v1/moderation/requests/[id]",
  "v1/moderation/requests/[id]/messages",
  "v1/posts/[id]/reviews",
  "v1/profiles/[username]/reviews",
  "v1/profiles/[username]/shop",
  "v1/requests/[id]/messages",
  "v1/shipping/garments",
  "v1/staff/shipping-variance",
]);

async function disputed(get: Lookup) {
  const body = (await get("/v1/moderation/disputes", STAFF)) as {
    items: { order_id: string }[];
  };
  const id = body.items[0]?.order_id;
  if (!id) throw new Error("/v1/moderation/disputes listed nothing");
  return { id };
}

async function liveId(get: Lookup) {
  const body = (await get("/v1/live")) as {
    now: { id: string }[];
    upcoming: { id: string }[];
  };
  const id = body.now[0]?.id ?? body.upcoming[0]?.id;
  if (!id) throw new Error("/v1/live listed no stream");
  return id;
}

const walk = (dir: string): string[] =>
  readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : [path];
  });

const modules = import.meta.glob<Record<string, unknown>>(
  "../app/api/mock/**/route.ts",
);
const routeKey = (file: string) =>
  relative(MOCK_DIR, file)
    .replaceAll("\\", "/")
    .replace(/\/route\.ts$/, "");
const getRoutes = walk(MOCK_DIR)
  .filter((f) => f.endsWith("/route.ts"))
  .map(routeKey);

async function handlerFor(key: string): Promise<Handler | undefined> {
  const load = modules[`../app/api/mock/${key}/route.ts`];
  if (!load) return undefined;
  return (await load()).GET as Handler | undefined;
}

/** Calls a mock GET by its API path ("/v1/events?mine=true"), finding the route folder whose pattern matches. */
async function call(
  path: string,
  actor?: string,
  params: Record<string, string> = {},
) {
  const [pathname, query = ""] = path.split("?");
  const parts = pathname!.split("/").filter(Boolean);
  let key = Object.keys(ROUTES).find((k) => {
    const kp = k.split("/");
    return (
      kp.length === parts.length &&
      kp.every((s, i) => /^\[.+\]$/.test(s) || s === parts[i])
    );
  });
  // Prefer the route whose literal segments match the most (stories/tray over stories/[id]).
  const literal = (k: string) =>
    k.split("/").filter((s, i) => s === parts[i]).length;
  for (const k of Object.keys(ROUTES)) {
    const kp = k.split("/");
    if (kp.length !== parts.length) continue;
    if (!kp.every((s, i) => /^\[.+\]$/.test(s) || s === parts[i])) continue;
    if (!key || literal(k) > literal(key)) key = k;
  }
  if (!key) throw new Error(`no mock route for ${path}`);
  const values = { ...params };
  key.split("/").forEach((s, i) => {
    const m = /^\[(.+)\]$/.exec(s);
    if (m && !(m[1]! in values)) values[m[1]!] = parts[i]!;
  });
  const fn = await handlerFor(key);
  const res = await fn!(
    new Request(
      `http://test/api/mock/${pathname!.replace(/^\//, "")}${query ? `?${query}` : ""}`,
      {
        headers: actor ? { "x-mock-actor": actor } : {},
      },
    ),
    { params: Promise.resolve(values) },
  );
  return res;
}

const lookup: Lookup = async (path, actor) => {
  const res = await call(path, actor);
  if (res.status !== 200) throw new Error(`${path} answered ${res.status}`);
  return res.json();
};

beforeAll(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
});
afterEach(() => vi.unstubAllEnvs());
beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
  resetReelsStore();
});

describe("mock answers are the API's shapes", () => {
  it("every GET mock route is called here or listed as unchecked", async () => {
    const gets: string[] = [];
    for (const key of getRoutes) if (await handlerFor(key)) gets.push(key);
    const missing = gets.filter((k) => !(k in ROUTES) && !(k in UNCHECKED));
    expect(
      missing,
      "GET mock routes with no entry in ROUTES or UNCHECKED",
    ).toEqual([]);
    const stale = [...Object.keys(ROUTES), ...Object.keys(UNCHECKED)].filter(
      (k) => !gets.includes(k),
    );
    expect(stale, "entries naming no GET mock route").toEqual([]);
  });

  it.each(Object.entries(ROUTES))("GET %s", async (key, route) => {
    const { _actor, ...params } =
      typeof route.params === "function"
        ? await route.params(lookup)
        : (route.params ?? {});
    const actor = _actor ?? route.actor;
    const path = `/${key.replace(/\[(?:\.\.\.)?(.+?)\]/g, (_, name: string) => params[name] ?? name)}`;
    const res = await call(
      `${path}${route.query ? `?${route.query}` : ""}`,
      actor,
      params,
    );
    expect(res.status, `${path} answered ${res.status}`).toBeLessThan(300);
    const template = matchPath(
      spec,
      `/api/${key.replace(/\[(?:\.\.\.)?(.+?)\]/g, "{$1}")}`.replace(/\/$/, ""),
    );
    expect(template, `${key} is not a path in openapi.yaml`).not.toBeNull();
    const schema =
      ANSWERS[template!]?.schema ?? responseSchema(spec, "GET", template!);
    if (UNDOCUMENTED.has(key)) {
      expect(
        schema,
        `${template} is documented now: drop it from UNDOCUMENTED`,
      ).toBeNull();
      return;
    }
    expect(
      schema,
      `${template} documents no JSON answer: document it or list it in UNDOCUMENTED`,
    ).not.toBeNull();
    const findings: string[] = [];
    validate(spec, schema, await res.json(), `GET ${template}`, findings, {
      go,
    });
    expect([...new Set(findings)].filter((f) => !knownGap(f))).toEqual([]);
  });
});
