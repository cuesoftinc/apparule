// In-memory press, buyer and wholesale state for TEST_MODE (the mock API of
// press and buyer accounts). One request in, one { status, body } out.
import type {
  Accreditation,
  BuyerProfile,
  Inquiry,
  PressKit,
  PressProfile,
  Verification,
  WholesaleTerms,
} from "@/models/entities/trade";
import { routeAccounts } from "./accounts-trade";
import type { MockOrder, MockSample } from "./wholesale-orders";
import { routeWholesale } from "./wholesale-orders";
import { MockApiError } from "./http";
import { getModelsStore } from "./models-store";
import { getStore } from "./store";

const NOW = () => new Date().toISOString();
const isStaffUser = (username: string) => {
  try {
    return getStore().accountByUsername(username).is_staff;
  } catch {
    return false;
  }
};
const unverified = (): Verification => ({
  status: "unverified",
  badge: false,
  requested_at: null,
  decided_at: null,
});

export interface TradeReply {
  status: number;
  body: unknown;
  /** A text/csv attachment instead of a JSON body. */
  csv?: string;
}

const ok = (body: unknown, status = 200): TradeReply => ({ status, body });
const gone = (): TradeReply => ({ status: 204, body: null });

export class TradeStore {
  press = new Map<string, PressProfile>();
  buyers = new Map<string, BuyerProfile>();
  kits = new Map<string, PressKit>();
  lookPrices = new Map<
    string,
    { price_minor: number; currency: string; min_units: number }
  >();
  terms = new Map<string, WholesaleTerms>();
  accreditations: (Accreditation & { press_username: string; host: string })[] =
    [];
  inquiries = new Map<
    string,
    Inquiry & { buyer_username: string; designer_username: string }
  >();
  orders: MockOrder[] = [];
  samples: MockSample[] = [];
  private n = 0;
  private id(prefix: string) {
    return `${prefix}-${(this.n += 1)}`;
  }

  /** A kit as a reader sees it: the lookbook, and whether this viewer may download. */
  kitView(kit: PressKit, actor: string, canEdit: boolean): PressKit {
    return {
      ...kit,
      lookbook: kit.lookbook ?? [],
      can_edit: canEdit,
      downloadable:
        canEdit ||
        isStaffUser(actor) ||
        this.press.get(actor)?.verification.status === "verified",
    };
  }

  /** A verified press account the host approved for this event gets into its ticketed streams. */
  pressAdmitted(username: string, eventId: string): boolean {
    return (
      this.press.get(username)?.verification.status === "verified" &&
      this.accreditations.some(
        (a) =>
          a.press_username === username &&
          a.event_id === eventId &&
          a.state === "approved",
      )
    );
  }

  /** A kit the actor can edit: their own, or an event's when they host. */
  private kitById(actor: string, id: string): PressKit {
    const own = this.kits.get(actor);
    if (own?.id === id) return own;
    const event = [...this.kits.entries()].find(
      ([key, kit]) => key.startsWith("event:") && kit.id === id,
    );
    if (event && actor === "kiki.adeyemi") return event[1];
    throw new MockApiError("not_found", "Not found", 404);
  }

  need(username: string, role: "press" | "buyer") {
    if (!getModelsStore().hasRole(username, role)) {
      throw new MockApiError(
        `${role}_required`,
        `Turn on the ${role} role first`,
        403,
        { reason: `${role}_required` },
      );
    }
  }

  private verification(
    current: Verification,
    body: { evidence_url?: string; note?: string },
  ): Verification {
    if (current.status === "pending" || current.status === "verified") {
      throw new MockApiError(
        "verification_not_open",
        "Already pending or done",
        409,
      );
    }
    if (!body.evidence_url && !body.note) {
      throw new MockApiError(
        "validation_failed",
        "Add a link or a note staff can check",
        422,
      );
    }
    return {
      status: "pending",
      badge: false,
      evidence_url: body.evidence_url ?? "",
      evidence_note: body.note ?? "",
      requested_at: NOW(),
      decided_at: null,
    };
  }

  /** Whether the event's press kit is published (GET /events/{id} press_kit_published). */
  eventKitPublished(eventId: string): boolean {
    return this.kits.get(`event:${eventId}`)?.published === true;
  }

  /** Routes one mock request; null when the path is not a trade path. */
  route(
    method: string,
    path: string,
    actor: string,
    body: Record<string, unknown>,
    query: URLSearchParams = new URLSearchParams(),
  ): TradeReply | null {
    const added =
      routeAccounts(this, method, path, actor, body, query) ??
      routeWholesale(this, method, path, actor, body, query);
    if (added) return added;
    const m = (re: RegExp) => path.match(re);
    let r: RegExpMatchArray | null;

    if (path === "me/press-profile") {
      if (method === "GET") {
        this.need(actor, "press");
        return ok(this.press.get(actor));
      }
      if (method === "PUT") {
        const outlet = String(body.outlet ?? "").trim();
        if (!outlet)
          throw new MockApiError(
            "validation_failed",
            "Outlet is required",
            422,
          );
        getModelsStore().enableRole(actor, "press");
        const before = this.press.get(actor);
        const changed =
          before !== undefined &&
          (before.outlet !== outlet ||
            before.outlet_url !== String(body.outlet_url ?? ""));
        const next: PressProfile = {
          outlet,
          outlet_url: String(body.outlet_url ?? ""),
          job_title: String(body.job_title ?? ""),
          country: String(body.country ?? ""),
          bio: String(body.bio ?? ""),
          verification: before && !changed ? before.verification : unverified(),
        };
        this.press.set(actor, next);
        return ok(next);
      }
      if (method === "DELETE") {
        getModelsStore().disableRole(actor, "press");
        return gone();
      }
    }
    if (path === "me/press-profile/verification" && method === "POST") {
      this.need(actor, "press");
      const profile = this.press.get(actor)!;
      profile.verification = this.verification(profile.verification, {
        evidence_url: body.evidence_url as string,
        note: body.note as string,
      });
      return ok(profile);
    }
    if (path === "me/buyer-profile") {
      if (method === "GET") {
        this.need(actor, "buyer");
        return ok(this.buyers.get(actor));
      }
      if (method === "PUT") {
        const name = String(body.store_name ?? "").trim();
        if (!name)
          throw new MockApiError(
            "validation_failed",
            "Store name is required",
            422,
          );
        getModelsStore().enableRole(actor, "buyer");
        const before = this.buyers.get(actor);
        const changed =
          before !== undefined &&
          (before.store_name !== name ||
            before.website !== String(body.website ?? ""));
        const next: BuyerProfile = {
          store_name: name,
          store_type:
            body.store_type === "retail_buyer" ? "retail_buyer" : "boutique",
          city: String(body.city ?? ""),
          country: String(body.country ?? ""),
          website: String(body.website ?? ""),
          about: String(body.about ?? ""),
          verification: before && !changed ? before.verification : unverified(),
        };
        this.buyers.set(actor, next);
        return ok(next);
      }
      if (method === "DELETE") {
        getModelsStore().disableRole(actor, "buyer");
        return gone();
      }
    }
    if (path === "me/buyer-profile/verification" && method === "POST") {
      this.need(actor, "buyer");
      const profile = this.buyers.get(actor)!;
      profile.verification = this.verification(profile.verification, {
        evidence_url: body.evidence_url as string,
        note: body.note as string,
      });
      return ok(profile);
    }
    if (path === "me/accreditations" && method === "GET") {
      this.need(actor, "press");
      return ok({
        items: this.accreditations.filter((a) => a.press_username === actor),
        next_cursor: null,
      });
    }
    if ((r = m(/^events\/([^/]+)\/accreditations$/))) {
      if (method === "POST") {
        this.need(actor, "press");
        const item = {
          id: this.id("acc"),
          event_id: r[1],
          state: "requested" as const,
          note: String(body.note ?? ""),
          decision_note: "",
          pass_code: null,
          created_at: NOW(),
          decided_at: null,
          press_username: actor,
          host: "kiki.adeyemi",
          press: {
            ...this.press.get(actor)!,
            person: { username: actor, display_name: actor },
          },
        };
        this.accreditations.push(item);
        return ok(item, 201);
      }
      if (method === "GET") {
        return ok({
          items: this.accreditations.filter((a) => a.event_id === r![1]),
          next_cursor: null,
        });
      }
    }
    if (
      (r = m(/^accreditations\/([^/]+)\/(approve|decline)$/)) &&
      method === "POST"
    ) {
      const item = this.accreditations.find((a) => a.id === r![1]);
      if (!item) throw new MockApiError("not_found", "Not found", 404);
      if (item.state !== "requested") {
        throw new MockApiError(
          "accreditation_not_requested",
          "Already answered",
          409,
        );
      }
      item.state = r[2] === "approve" ? "approved" : "declined";
      item.pass_code = r[2] === "approve" ? "PRESS-ABCD-2345" : null;
      item.decided_at = NOW();
      return ok(item);
    }
    if ((r = m(/^designers\/([^/]+)\/press-kit$/)) && method === "GET") {
      let kit = this.kits.get(r[1]);
      if (!kit && r[1] === actor) {
        kit = {
          id: this.id("kit"),
          published: false,
          bio: "",
          contact: null,
          contact_held: false,
          images: [],
          can_edit: true,
        };
        this.kits.set(actor, kit);
      }
      if (!kit || (!kit.published && r[1] !== actor))
        throw new MockApiError("not_found", "Not found", 404);
      return ok(this.kitView(kit, actor, r[1] === actor));
    }
    if ((r = m(/^events\/([^/]+)\/press-kit$/))) {
      const key = `event:${r[1]}`;
      const host = actor === "kiki.adeyemi";
      if (method === "PUT") {
        if (!host) throw new MockApiError("forbidden", "Hosts only", 403);
        const kit: PressKit = {
          id: this.kits.get(key)?.id ?? this.id("kit"),
          published: Boolean(body.published),
          bio: String(body.bio ?? ""),
          contact: {
            name: String(body.contact_name ?? ""),
            email: String(body.contact_email ?? ""),
            phone: String(body.contact_phone ?? ""),
          },
          contact_held: false,
          images: this.kits.get(key)?.images ?? [],
          lookbook: this.kits.get(key)?.lookbook ?? [],
          can_edit: true,
        };
        this.kits.set(key, kit);
        return ok(this.kitView(kit, actor, true));
      }
      if (method === "GET") {
        let kit = this.kits.get(key);
        if (!kit && host) {
          kit = {
            id: this.id("kit"),
            published: false,
            bio: "",
            contact: null,
            contact_held: false,
            images: [],
            can_edit: true,
          };
          this.kits.set(key, kit);
        }
        if (!kit || (!kit.published && !host))
          throw new MockApiError("not_found", "Not found", 404);
        return ok(this.kitView(kit, actor, host));
      }
    }
    if ((r = m(/^press-kits\/([^/]+)\/images$/)) && method === "POST") {
      const kit = this.kitById(actor, r[1]);
      const image = {
        id: this.id("img"),
        caption: String(body.caption ?? ""),
        url: null,
      };
      const lookbook = body.kind === "lookbook";
      const pages = (kit.lookbook ??= []);
      if (lookbook ? pages.length >= 40 : kit.images.length >= 24) {
        throw new MockApiError("kit_full", "This kit is full", 409);
      }
      (lookbook ? pages : kit.images).push(image);
      return ok(image, 201);
    }
    if (
      (r = m(/^press-kits\/([^/]+)\/images\/([^/]+)$/)) &&
      method === "DELETE"
    ) {
      const kit = this.kitById(actor, r[1]);
      kit.images = kit.images.filter((i) => i.id !== r![2]);
      kit.lookbook = (kit.lookbook ?? []).filter((i) => i.id !== r![2]);
      return ok(undefined, 204);
    }
    if (path === "me/press-kit" && method === "PUT") {
      const kit: PressKit = {
        id: this.kits.get(actor)?.id ?? this.id("kit"),
        published: Boolean(body.published),
        bio: String(body.bio ?? ""),
        contact: {
          name: String(body.contact_name ?? ""),
          email: String(body.contact_email ?? ""),
          phone: String(body.contact_phone ?? ""),
        },
        contact_held: false,
        images: this.kits.get(actor)?.images ?? [],
        lookbook: this.kits.get(actor)?.lookbook ?? [],
        can_edit: true,
      };
      this.kits.set(actor, kit);
      return ok(this.kitView(kit, actor, true));
    }
    if (path === "press/replays" && method === "GET") {
      this.need(actor, "press");
      if (this.press.get(actor)?.verification.status !== "verified") {
        throw new MockApiError(
          "forbidden",
          "Early access opens once staff verify your press account",
          403,
          {
            reason: "press_unverified",
          },
        );
      }
      return ok({
        items: [
          {
            id: this.id("rep"),
            caption: "Lagos Runway, Opening Night",
            designer: {
              username: "kiki.adeyemi",
              display_name: "Kiki Adeyemi",
            },
            duration_ms: 1_800_000,
            playback: { state: "processing" },
          },
        ],
        next_cursor: null,
      });
    }
    if ((r = m(/^me\/wholesale\/looks\/([^/]+)$/))) {
      if (method === "PUT") {
        const price = Number(body.price_minor);
        const units = Number(body.min_units);
        if (
          !(price > 0) ||
          !(units >= 1) ||
          !/^[A-Z]{3}$/.test(String(body.currency))
        ) {
          throw new MockApiError("validation_failed", "Invalid price", 422);
        }
        this.lookPrices.set(`${actor}:${r[1]}`, {
          price_minor: price,
          currency: String(body.currency),
          min_units: units,
        });
        return ok({ post_id: r[1], visible: true });
      }
      if (method === "DELETE") {
        this.lookPrices.delete(`${actor}:${r[1]}`);
        return ok(undefined, 204);
      }
    }
    if (path === "me/wholesale") {
      if (method === "GET") {
        const looks = [
          { post_id: "look-1", caption: "Ankara Wrap Dress" },
          { post_id: "look-2", caption: "Aso Oke Set" },
        ].map((look) => {
          const price = this.lookPrices.get(`${actor}:${look.post_id}`);
          return {
            ...look,
            image_url: null,
            price_minor: price?.price_minor ?? null,
            currency: price?.currency ?? this.terms.get(actor)?.currency ?? "",
            min_units: price?.min_units ?? 1,
            visible: Boolean(price),
          };
        });
        return ok({ terms: this.terms.get(actor) ?? defaultTerms(), looks });
      }
      if (method === "PUT") {
        const t = { ...defaultTerms(), ...(body as Partial<WholesaleTerms>) };
        this.terms.set(actor, t);
        return ok(t);
      }
    }
    if ((r = m(/^designers\/([^/]+)\/wholesale$/)) && method === "GET") {
      this.need(actor, "buyer");
      const terms = this.terms.get(r[1]);
      if (!terms?.enabled)
        throw new MockApiError("not_found", "Not found", 404);
      const locked = this.buyers.get(actor)?.verification.status !== "verified";
      return ok({
        designer: { username: r[1], display_name: r[1] },
        terms,
        looks: [
          {
            post_id: "look-1",
            caption: "Ankara Wrap Dress",
            image_url: null,
            price_minor: locked || !terms.currency ? null : 48_000,
            currency: terms.currency ?? "",
            min_units: 6,
            visible: true,
          },
        ],
        prices_locked: locked,
      });
    }
    if (
      (r = m(/^designers\/([^/]+)\/wholesale-inquiries$/)) &&
      method === "POST"
    ) {
      this.need(actor, "buyer");
      if (!this.terms.get(r[1])?.enabled)
        throw new MockApiError("not_found", "Not found", 404);
      const subject = String(body.subject ?? "").trim();
      const message = String(body.message ?? "").trim();
      if (!subject || !message)
        throw new MockApiError(
          "validation_failed",
          "Subject and message are required",
          422,
        );
      const buyer = this.buyers.get(actor)!;
      const at = NOW();
      const inquiry = {
        id: this.id("inq"),
        subject,
        state: "open" as const,
        as: "buyer" as const,
        buyer: { id: actor, username: actor, display_name: actor },
        buyer_status: buyer.verification.status,
        store_name: buyer.store_name,
        designer: { id: r[1], username: r[1], display_name: r[1] },
        created_at: at,
        last_message_at: at,
        last_message: message,
        messages: [
          {
            id: this.id("msg"),
            sender_id: actor,
            body: message,
            quote: null,
            created_at: at,
          },
        ],
        buyer_username: actor,
        designer_username: r[1],
      };
      this.inquiries.set(inquiry.id, inquiry);
      return ok(inquiry, 201);
    }
    if (path === "me/wholesale-inquiries" && method === "GET") {
      return ok({
        items: [...this.inquiries.values()]
          .filter(
            (i) => i.buyer_username === actor || i.designer_username === actor,
          )
          .map((i) => this.view(i, actor, false)),
        next_cursor: null,
      });
    }
    if ((r = m(/^wholesale-inquiries\/([^/]+)$/)) && method === "GET") {
      return ok(this.view(this.party(r[1], actor), actor, true));
    }
    if (
      (r = m(/^wholesale-inquiries\/([^/]+)\/messages$/)) &&
      method === "POST"
    ) {
      const i = this.party(r[1], actor);
      if (i.state !== "open")
        throw new MockApiError("inquiry_closed", "This inquiry is closed", 409);
      const text = String(body.body ?? "").trim();
      if (!text)
        throw new MockApiError(
          "validation_failed",
          "Message must be 1-2000 characters",
          422,
        );
      if (body.quote && i.designer_username !== actor) {
        throw new MockApiError(
          "forbidden",
          "Only the designer sends a quote",
          403,
          { reason: "quote_designer_only" },
        );
      }
      const message = {
        id: this.id("msg"),
        sender_id: actor,
        body: text,
        quote: (body.quote as null) ?? null,
        created_at: NOW(),
      };
      i.messages!.push(message);
      i.last_message = text;
      i.last_message_at = message.created_at;
      return ok(message, 201);
    }
    if ((r = m(/^wholesale-inquiries\/([^/]+)\/close$/)) && method === "POST") {
      const i = this.party(r[1], actor);
      i.state = "closed";
      return ok(this.view(i, actor, true));
    }
    return null;
  }

  private party(id: string, actor: string) {
    const i = this.inquiries.get(id);
    if (!i || (i.buyer_username !== actor && i.designer_username !== actor)) {
      throw new MockApiError("not_found", "Not found", 404);
    }
    return i;
  }

  private view(
    i: Inquiry & { designer_username: string },
    actor: string,
    withMessages: boolean,
  ): Inquiry {
    const { messages, ...rest } = i;
    return {
      ...rest,
      as: i.designer_username === actor ? "designer" : "buyer",
      ...(withMessages ? { messages } : {}),
    };
  }
}

function defaultTerms(): WholesaleTerms {
  return {
    enabled: false,
    min_order_units: 1,
    min_order_minor: null,
    currency: null,
    lead_time_days: 30,
    terms: "",
  };
}

type Global = typeof globalThis & { __tradeStore?: TradeStore };
export function getTradeStore(): TradeStore {
  const g = globalThis as Global;
  g.__tradeStore ??= new TradeStore();
  return g.__tradeStore;
}

export function resetTradeStore(): TradeStore {
  const g = globalThis as Global;
  g.__tradeStore = new TradeStore();
  return g.__tradeStore;
}
