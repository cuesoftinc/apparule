// TEST_MODE twin of the press and buyer account routes added with R122 (staff
// queue, public press profile, live press access, kit downloads, wholesale
// orders and samples). TradeStore.route hands every path here first.
import { publicAsset } from "@/lib/public-asset";
import type {
  BuyerProfile,
  PressProfile,
  Verification,
  VerificationKind,
  VerificationQueueItem,
} from "@/models/entities/trade";
import { MockApiError } from "./http";
import { getLiveScale } from "./live-scale-store";
import { getLiveStore } from "./live-store";
import { getStore } from "./store";
import type { TradeReply, TradeStore } from "./trade-store";

const NOW = () => new Date().toISOString();
const ok = (body: unknown, status = 200): TradeReply => ({ status, body });

/** The account behind a username, or null for a name the mock does not know. */
function accountOf(username: string) {
  try {
    return getStore().accountByUsername(username);
  } catch {
    return null;
  }
}

export function personRef(
  store: TradeStore,
  username: string,
): VerificationQueueItem["person"] {
  const account = accountOf(username);
  return {
    id: account?.id ?? username,
    username,
    display_name: account?.display_name ?? username,
    avatar_url: account?.avatar_url ?? null,
    press_verified:
      store.press.get(username)?.verification.status === "verified",
    buyer_verified:
      store.buyers.get(username)?.verification.status === "verified",
  };
}

function needStaff(actor: string) {
  if (!accountOf(actor)?.is_staff) {
    throw new MockApiError("forbidden", "Staff only", 403);
  }
}

function queueItem(
  store: TradeStore,
  kind: VerificationKind,
  username: string,
): VerificationQueueItem | null {
  if (kind === "press") {
    const p = store.press.get(username);
    if (!p) return null;
    return {
      kind,
      person: personRef(store, username),
      name: p.outlet,
      detail: {
        url: p.outlet_url,
        role: p.job_title,
        city: "",
        country: p.country,
        about: p.bio,
      },
      verification: p.verification,
    };
  }
  const b = store.buyers.get(username);
  if (!b) return null;
  return {
    kind,
    person: personRef(store, username),
    name: b.store_name,
    detail: {
      url: b.website,
      role: b.store_type,
      city: b.city,
      country: b.country,
      about: b.about,
    },
    verification: b.verification,
  };
}

export function routeAccounts(
  store: TradeStore,
  method: string,
  path: string,
  actor: string,
  body: Record<string, unknown>,
  query: URLSearchParams,
): TradeReply | null {
  const m = (re: RegExp) => path.match(re);
  let r: RegExpMatchArray | null;

  if (path === "staff/verifications" && method === "GET") {
    needStaff(actor);
    const kind: VerificationKind =
      query.get("kind") === "buyer" ? "buyer" : "press";
    const wanted = query.get("state") ?? "pending";
    const names = [...(kind === "press" ? store.press : store.buyers).keys()];
    const items = names
      .map((name) => queueItem(store, kind, name))
      .filter(
        (item): item is VerificationQueueItem =>
          item !== null && item.verification.status === wanted,
      );
    return ok({ items, next_cursor: null });
  }
  if (
    (r = m(/^staff\/verifications\/(press|buyer)\/([^/]+)$/)) &&
    method === "POST"
  ) {
    needStaff(actor);
    const kind = r[1] as VerificationKind;
    const profile: PressProfile | BuyerProfile | undefined = (
      kind === "press" ? store.press : store.buyers
    ).get(r[2]);
    if (!profile) throw new MockApiError("not_found", "Not found", 404);
    const note = String(body.note ?? "").trim();
    if (body.decision !== "approve" && body.decision !== "reject") {
      throw new MockApiError(
        "validation_failed",
        "Choose approve or reject",
        422,
      );
    }
    if (body.decision === "reject" && !note) {
      throw new MockApiError(
        "validation_failed",
        "Say why the request is not approved",
        422,
      );
    }
    if (profile.verification.status !== "pending") {
      throw new MockApiError(
        "verification_not_pending",
        "Nothing is waiting for a decision",
        409,
      );
    }
    const approved = body.decision === "approve";
    const decided: Verification = {
      ...profile.verification,
      status: approved ? "verified" : "rejected",
      badge: approved,
      decision_note: note,
      decided_at: NOW(),
    };
    profile.verification = decided;
    return ok(queueItem(store, kind, r[2]));
  }
  if ((r = m(/^press\/([^/]+)$/)) && r[1] !== "replays" && method === "GET") {
    const profile = store.press.get(r[1]);
    if (!profile) throw new MockApiError("not_found", "Not found", 404);
    const mine = r[1] === actor || accountOf(actor)?.is_staff;
    const { evidence_url, evidence_note, ...shown } = profile.verification;
    void evidence_url;
    void evidence_note;
    return ok({
      person: personRef(store, r[1]),
      outlet: profile.outlet,
      outlet_url: profile.outlet_url,
      job_title: profile.job_title,
      country: profile.country,
      bio: profile.bio,
      verification: mine ? profile.verification : shown,
    });
  }
  if (
    (r = m(/^press-kits\/([^/]+)\/downloads(?:\/([^/]+))?$/)) &&
    method === "GET"
  ) {
    const entry = [...store.kits.entries()].find(([, k]) => k.id === r![1]);
    if (!entry) throw new MockApiError("not_found", "Not found", 404);
    const [key, kit] = entry;
    const owner =
      key === actor || (key.startsWith("event:") && actor === "kiki.adeyemi");
    if (!owner && !accountOf(actor)?.is_staff) {
      if (!kit.published) throw new MockApiError("not_found", "Not found", 404);
      store.need(actor, "press");
      if (store.press.get(actor)?.verification.status !== "verified") {
        throw new MockApiError(
          "forbidden",
          "Downloads open once staff verify your press account",
          403,
          { reason: "press_unverified" },
        );
      }
    }
    const expires_at = new Date(Date.now() + 15 * 60_000).toISOString();
    const files = [
      ...kit.images.map((im) => ({ im, kind: "photo" as const })),
      ...(kit.lookbook ?? []).map((im) => ({ im, kind: "lookbook" as const })),
    ].map(({ im, kind }, index, all) => {
      const n = all.filter((x, i) => x.kind === kind && i <= index).length;
      return {
        id: im.id,
        kind,
        caption: im.caption,
        filename: `${kind}-${String(n).padStart(2, "0")}.jpg`,
        url: im.url ?? publicAsset("/demo/outfit-w00.jpg"),
      };
    });
    if (r[2]) {
      const file = files.find((f) => f.id === r![2]);
      if (!file) throw new MockApiError("not_found", "Not found", 404);
      return ok({ ...file, expires_at });
    }
    return ok({ kit_id: kit.id, bio: kit.bio, expires_at, files });
  }
  if ((r = m(/^live\/([^/]+)\/press-access$/)) && method === "GET") {
    store.need(actor, "press");
    const stream = getLiveStore().stream(actor, r[1]);
    if (getLiveScale().facts(r[1], stream).access !== "ticketed") {
      throw new MockApiError("not_found", "Not found", 404);
    }
    const eventId = stream.event_id ?? "event-ade-aso-oke-night";
    const mine = store.accreditations
      .filter((a) => a.event_id === eventId && a.press_username === actor)
      .at(-1);
    const verified = store.press.get(actor)?.verification.status === "verified";
    const state = mine?.state ?? "none";
    return ok({
      event_id: eventId,
      verified,
      state,
      can_request:
        verified && ["none", "declined", "withdrawn"].includes(state),
      accreditation_id: mine?.id ?? null,
      pass_code: mine?.pass_code ?? null,
    });
  }
  return null;
}
