// TEST_MODE twin of the client book (R21) and the measurement shares (R5):
// the same routes, rules and answers as api/common, so the app is built and
// looked at before the backend ships.
import type {
  Client,
  ClientConsent,
  ClientConsentLink,
  ClientConsentSent,
  ClientCopy,
  ClientCopySent,
  ClientDetail,
  ClientInput,
  ClientOrder,
  ClientSession,
  ClientShare,
  MeasurementShare,
  ShareStatus,
} from "@/models/entities/client-book";
import type {
  MeasurementSession,
  MeasurementTemplate,
} from "@/models/entities/measurement";
import type { Account, CommissionRequest, Notification } from "@/models";
import { uuid } from "@/lib/uuid";
import { MockApiError } from "./http";
import { readMeasurements } from "./photo-measures";
import { daysAgo } from "./seed";

interface MockClient {
  id: string;
  owner: string;
  name: string;
  contact: string;
  notes: string;
  template: "women" | "men" | null;
  origin: "manual" | "shared";
  /** The client account an entry made by their share comes from. */
  source: string | null;
  created_at: string;
  updated_at: string;
}

interface MockShare {
  id: string;
  client_id: string;
  designer: string;
  account: string;
  status: ShareStatus;
  requested_by: "designer" | "client";
  consented_at: string | null;
  revoked_at: string | null;
  created_at: string;
}

/** What the book reads of the store it sits in. */
export interface BookHost {
  accountByUsername(username: string): Account;
  sessions: MeasurementSession[];
  listOf(session: MeasurementSession): MeasurementTemplate | null;
  orders: CommissionRequest[];
  accounts: Account[];
  notifications: Notification[];
}

interface MockCopy {
  client_id: string;
  designer: string;
  expires_at: string;
  stopped: boolean;
  /** Closed by the designer: the link reads as expired. */
  revoked: boolean;
  /** What the copy was sent with; values taken later never show through its link. */
  measurements: { name: string; value_cm: number }[];
  measured_at: string | null;
}

const COPY_DAYS = 14;
const CONSENT_DAYS = 7;
const CONSENT_TEXT_VERSION = "1";

/** One ask of a shop customer for consent by link (flows/designer.md section 7). */
interface MockConsent {
  client_id: string;
  designer: string;
  channel: "email" | "sms";
  measures: string[];
  created_at: string;
  expires_at: string;
  decision: "granted" | "declined" | "replaced" | "cancelled" | null;
  decided_at: string | null;
  answered_by: "self" | "parent" | null;
  withdrawn_at: string | null;
}

const id = (prefix: string) => `${prefix}-${uuid().slice(0, 8)}`;

function effective(
  session: MeasurementSession,
  list: MeasurementTemplate | null,
) {
  const out = new Map<string, MeasurementSession["measurements"][number]>();
  for (const m of readMeasurements(session, list).measurements)
    out.set(m.name, m);
  return [...out.values()];
}

function scan(
  clientId: string,
  at: string,
  values: Record<string, number>,
  extra: Partial<MeasurementSession> = {},
): MeasurementSession {
  const sid = id("sess");
  return {
    id: sid,
    customer_id: clientId,
    method: "manual",
    input_height_cm: null,
    status: "complete",
    pipeline_meta: {},
    created_at: at,
    measurements: Object.entries(values).map(([name, value_cm], i) => ({
      id: `${sid}-m${i}`,
      session_id: sid,
      name,
      value_cm,
      source: "pipeline" as const,
      confidence: null,
    })),
    ...extra,
  };
}

export class ClientBook {
  clients: MockClient[] = [];
  shares: MockShare[] = [];
  /** session id → weight a capture was asked with (R38). */
  weights = new Map<string, number>();

  constructor(private host: BookHost) {
    this.seed();
  }

  private seed() {
    const owner = "amara.designs";
    const add = (
      name: string,
      contact: string,
      notes: string,
      template: "women" | "men",
      daysOld: number,
    ) => {
      const c: MockClient = {
        id: id("cl"),
        owner,
        name,
        contact,
        notes,
        template,
        origin: "manual",
        source: null,
        created_at: daysAgo(daysOld),
        updated_at: daysAgo(daysOld),
      };
      this.clients.push(c);
      return c;
    };
    const zainab = add(
      "Zainab Bello",
      "+234 803 555 0142",
      "Prefers linen. Fittings on Saturdays.",
      "women",
      40,
    );
    const emeka = add(
      "Emeka Umeh",
      "+234 810 555 0177",
      "Agbada, wedding in March.",
      "men",
      31,
    );
    const ngozi = add(
      "Ngozi Okafor",
      "ngozi.okafor@example.com",
      "",
      "women",
      20,
    );
    add("Tolu Adewale", "+234 807 555 0108", "Allergic to wool.", "women", 9);
    add("Dayo Martins", "", "", "men", 3);
    this.host.sessions.push(
      scan(zainab.id, daysAgo(6), {
        shoulder: 38.5,
        bust: 92,
        under_bust: 81,
        waist: 74.5,
        hip: 101,
        half_length: 41,
        gown_length: 138,
        sleeve_length: 58,
      }),
      scan(zainab.id, daysAgo(40), { bust: 90.5, waist: 72, hip: 99.5 }),
      scan(
        emeka.id,
        daysAgo(15),
        {
          shoulder: 47,
          chest: 104,
          waist: 92,
          hip: 100,
          neck: 40,
          sleeve_length: 64,
          top_length: 76,
        },
        { method: "mediapipe_2d_v2", input_height_cm: 181 },
      ),
      scan(ngozi.id, daysAgo(11), { shoulder: 39, bust: 95, waist: 78 }),
    );
    const w = this.host.sessions.find((s) => s.customer_id === emeka.id);
    if (w) this.weights.set(w.id, 84);

    // A shared one: Kiki shared her own measurements with Amara.
    const kiki = this.host.accountByUsername("kiki.adeyemi");
    const shared: MockClient = {
      id: id("cl"),
      owner,
      name: "Kiki Adeyemi",
      contact: "",
      notes: "",
      template: kiki.measurement_template ?? "women",
      origin: "shared",
      source: kiki.username,
      created_at: daysAgo(14),
      updated_at: daysAgo(14),
    };
    this.clients.push(shared);
    this.shares.push({
      id: id("sh"),
      client_id: shared.id,
      designer: owner,
      account: kiki.username,
      status: "active",
      requested_by: "client",
      consented_at: daysAgo(14),
      revoked_at: null,
      created_at: daysAgo(14),
    });
  }

  // -- reads ---------------------------------------------------------------

  private mine(designer: string, id: string): MockClient {
    const c = this.clients.find((x) => x.id === id && x.owner === designer);
    // another designer's client reads as missing, never forbidden
    if (!c) throw new MockApiError("not_found", "Not found", 404);
    return c;
  }

  private requireDesigner(username: string) {
    const account = this.host.accountByUsername(username);
    if (!account.designer.enabled) {
      throw new MockApiError(
        "designer_profile_required",
        "Enable a designer profile to keep a client book",
        403,
      );
    }
  }

  /** Whether a session of the store belongs to this designer's book. */
  ownsCustomer(username: string, customerId: string): boolean {
    return this.clients.some(
      (c) => c.id === customerId && c.owner === username,
    );
  }

  private shareOf(clientId: string): MockShare | null {
    return this.shares.find((s) => s.client_id === clientId) ?? null;
  }

  private shareView(sh: MockShare): ClientShare {
    const account = this.host.accountByUsername(sh.account);
    return {
      id: sh.id,
      status: sh.status,
      requested_by: sh.requested_by,
      username: account.username,
      display_name: account.display_name,
      avatar_url: account.avatar_url ?? null,
      consented_at: sh.consented_at,
      revoked_at: sh.revoked_at,
    };
  }

  private linkedAccount(c: MockClient): string | null {
    const sh = this.shareOf(c.id);
    return sh && sh.status === "active" ? sh.account : null;
  }

  listOf(clientId: string): MeasurementTemplate | null {
    return this.clients.find((c) => c.id === clientId)?.template ?? null;
  }

  private sessionsOf(c: MockClient): ClientSession[] {
    const own = this.host.sessions
      .filter(
        (s) =>
          s.customer_id === c.id &&
          (s.status === "complete" || s.status === "pending_save"),
      )
      .map((s) => this.sessionView(s, "tailor"));
    const linked = this.linkedAccount(c);
    const shared = linked
      ? this.host.sessions
          .filter(
            (s) =>
              s.customer_id === this.host.accountByUsername(linked).id &&
              s.status === "complete",
          )
          .map((s) => this.sessionView(s, "shared"))
      : [];
    return [...own, ...shared].sort(
      (a, b) =>
        new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
    );
  }

  private sessionView(
    s: MeasurementSession,
    source: "tailor" | "shared",
  ): ClientSession {
    return {
      id: s.id,
      source,
      method: s.method,
      status: s.status === "pending_save" ? "pending_save" : "complete",
      input_height_cm: s.input_height_cm,
      input_weight_kg: this.weights.get(s.id) ?? null,
      measurements: effective(s, this.host.listOf(s)),
      created_at: s.created_at,
    };
  }

  private ordersOf(designer: string, c: MockClient): ClientOrder[] {
    const linked = this.linkedAccount(c);
    if (!linked) return [];
    return this.host.orders
      .filter(
        (o) =>
          o.designer.username === designer && o.customer.username === linked,
      )
      .map((o) => ({
        id: o.id,
        order_number: o.order_number,
        caption: o.post.caption,
        status: o.status,
        quote_cents: o.quote_cents,
        currency: o.currency,
        created_at: o.created_at,
      }));
  }

  private view(designer: string, c: MockClient): Client {
    const sessions = this.sessionsOf(c);
    const sh = this.shareOf(c.id);
    return {
      id: c.id,
      name: c.name,
      contact: c.contact,
      notes: c.notes,
      template: c.template,
      origin: c.origin,
      share: sh ? this.shareView(sh) : null,
      consent: this.consentOf(c.id),
      measured_at: sessions[0]?.created_at ?? null,
      session_count: sessions.length,
      order_count: this.ordersOf(designer, c).length,
      created_at: c.created_at,
      updated_at: c.updated_at,
    };
  }

  list(designer: string, query: string, sort: string): Client[] {
    this.requireDesigner(designer);
    if (sort && !["name", "measured", "orders", "added"].includes(sort)) {
      throw new MockApiError(
        "validation_failed",
        "sort must be name, measured, orders or added",
        422,
      );
    }
    const q = query.trim().toLowerCase();
    const rows = this.clients
      .filter((c) => c.owner === designer)
      .filter(
        (c) =>
          q === "" ||
          c.name.toLowerCase().includes(q) ||
          c.contact.toLowerCase().includes(q),
      )
      .map((c) => this.view(designer, c));
    const byName = (a: Client, b: Client) =>
      a.name.toLowerCase().localeCompare(b.name.toLowerCase());
    const time = (v: string | null) => (v ? new Date(v).getTime() : -Infinity);
    rows.sort((a, b) => {
      if (sort === "measured")
        return time(b.measured_at) - time(a.measured_at) || byName(a, b);
      if (sort === "orders")
        return b.order_count - a.order_count || byName(a, b);
      if (sort === "added") return time(b.created_at) - time(a.created_at);
      return byName(a, b);
    });
    return rows;
  }

  detail(designer: string, clientId: string): ClientDetail {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    const sessions = this.sessionsOf(c);
    const newest = new Map<string, ClientDetail["latest"][number]>();
    for (const m of sessions.flatMap((s) => s.measurements)) {
      const newer = newest.get(m.name);
      if (!newer || (newer.less_certain && !m.less_certain))
        newest.set(m.name, m);
    }
    const latest = [...newest.values()];
    return {
      ...this.view(designer, c),
      latest,
      sessions,
      orders: this.ordersOf(designer, c),
    };
  }

  // -- writes --------------------------------------------------------------

  private validate(input: Partial<ClientInput>, partial: boolean) {
    if (!partial || input.name !== undefined) {
      const n = (input.name ?? "").trim();
      if (n.length < 1 || n.length > 80) {
        throw new MockApiError(
          "validation_failed",
          "A client needs a name of up to 80 characters",
          422,
        );
      }
    }
    if (input.template != null && !["women", "men"].includes(input.template)) {
      throw new MockApiError(
        "validation_failed",
        "Template must be women or men",
        422,
      );
    }
  }

  create(designer: string, input: Partial<ClientInput>): ClientDetail {
    this.requireDesigner(designer);
    this.validate(input, false);
    const now = new Date().toISOString();
    const c: MockClient = {
      id: id("cl"),
      owner: designer,
      name: input.name!.trim(),
      contact: (input.contact ?? "").trim(),
      notes: input.notes ?? "",
      template: input.template ?? null,
      origin: "manual",
      source: null,
      created_at: now,
      updated_at: now,
    };
    this.clients.push(c);
    return this.detail(designer, c.id);
  }

  update(
    designer: string,
    clientId: string,
    patch: Partial<ClientInput>,
  ): ClientDetail {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    this.validate(patch, true);
    if (patch.name !== undefined) c.name = patch.name.trim();
    if (patch.contact !== undefined) c.contact = patch.contact.trim();
    if (patch.notes !== undefined) c.notes = patch.notes;
    if (patch.template != null) c.template = patch.template;
    c.updated_at = new Date().toISOString();
    return this.detail(designer, clientId);
  }

  remove(designer: string, clientId: string) {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    this.clients = this.clients.filter((x) => x.id !== c.id);
    this.shares = this.shares.filter((s) => s.client_id !== c.id);
    const gone = new Set(
      this.host.sessions.filter((s) => s.customer_id === c.id).map((s) => s.id),
    );
    this.host.sessions.splice(
      0,
      this.host.sessions.length,
      ...this.host.sessions.filter((s) => !gone.has(s.id)),
    );
  }

  /** The client a session is made for, checked to be the designer's. */
  target(designer: string, clientId: string): MockClient {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    this.requireConsent(c.id);
    return c;
  }

  // -- consent by link -----------------------------------------------------

  private consents = new Map<string, MockConsent>();

  private consentState(k: MockConsent): ClientConsent["state"] | "closed" {
    if (k.withdrawn_at) return "withdrawn";
    if (k.decision === "granted") return "granted";
    if (k.decision === "declined") return "declined";
    if (k.decision || Date.parse(k.expires_at) <= Date.now()) return "expired";
    return "pending";
  }

  /** The newest ask of the client that was not replaced or cancelled, as the designer reads it. */
  private latestConsent(clientId: string): MockConsent | null {
    let latest: MockConsent | null = null;
    for (const k of this.consents.values()) {
      if (k.client_id !== clientId) continue;
      if (k.decision === "replaced" || k.decision === "cancelled") continue;
      if (!latest || k.created_at >= latest.created_at) latest = k;
    }
    return latest;
  }

  private consentOf(clientId: string): ClientConsent | null {
    const k = this.latestConsent(clientId);
    if (!k) return null;
    return {
      state: this.consentState(k) as ClientConsent["state"],
      channel: k.channel,
      measures: k.measures,
      text_version:
        k.decision === "granted" || k.decision === "declined"
          ? CONSENT_TEXT_VERSION
          : null,
      answered_by: k.answered_by,
      requested_at: k.created_at,
      expires_at: k.expires_at,
      decided_at: k.decided_at,
      withdrawn_at: k.withdrawn_at,
    };
  }

  /** Once a client was asked, measuring them and sending their copy need their agreement. */
  private requireConsent(clientId: string): boolean {
    const k = this.latestConsent(clientId);
    if (!k) return false;
    const state = this.consentState(k);
    if (state === "granted") return true;
    throw new MockApiError(
      "client_consent_required",
      "This client has not agreed yet. They can agree from the link you sent",
      409,
      { state },
    );
  }

  private eraseClient(clientId: string) {
    const gone = new Set(
      this.host.sessions
        .filter((s) => s.customer_id === clientId)
        .map((s) => s.id),
    );
    this.host.sessions.splice(
      0,
      this.host.sessions.length,
      ...this.host.sessions.filter((s) => !gone.has(s.id)),
    );
    for (const copy of this.copies.values()) {
      if (copy.client_id === clientId) {
        copy.revoked = true;
        copy.measurements = [];
        copy.measured_at = null;
      }
    }
  }

  /** POST /designer/clients/{id}/consent: the mock keeps the link instead of sending it. */
  askConsent(
    designer: string,
    clientId: string,
    body: { measures?: string[] },
  ): ClientConsentSent {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    if (this.linkedAccount(c)) {
      throw new MockApiError(
        "client_has_account",
        "This client shares from their own Apparule account, so no link is needed",
        409,
      );
    }
    const contact = c.contact.trim();
    const email = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(contact);
    const phone = /^\+[\d\s().-]{8,18}$/.test(contact);
    if (!email && !phone) {
      throw new MockApiError(
        "validation_failed",
        contact
          ? "The contact must be an email address or a phone number with its country code"
          : "Save an email address or a phone number with its country code for this client first",
        422,
      );
    }
    const latest = this.latestConsent(c.id);
    if (latest && this.consentState(latest) === "granted") {
      throw new MockApiError(
        "consent_already_granted",
        "This client already agreed",
        409,
      );
    }
    const ended = [...this.consents.values()].filter(
      (k) =>
        k.client_id === c.id &&
        (k.decision === "declined" || k.withdrawn_at) &&
        Date.now() - Date.parse(k.withdrawn_at ?? k.decided_at ?? "") <
          7 * 86_400_000,
    );
    if (ended.length > 0) {
      throw new MockApiError(
        "consent_cooling_off",
        "This client said no recently. Wait a week before asking again",
        409,
      );
    }
    const measures = [...new Set(body.measures ?? [])];
    if (measures.length === 0) {
      throw new MockApiError(
        "validation_failed",
        "Choose which measurements to ask about",
        422,
      );
    }
    for (const k of this.consents.values()) {
      if (k.client_id === c.id && k.decision === null) k.decision = "replaced";
    }
    const now = new Date();
    const expires_at = new Date(
      now.getTime() + CONSENT_DAYS * 86_400_000,
    ).toISOString();
    this.consents.set(`consent-${id("tok")}`, {
      client_id: c.id,
      designer,
      channel: email ? "email" : "sms",
      measures,
      created_at: now.toISOString(),
      expires_at,
      decision: null,
      decided_at: null,
      answered_by: null,
      withdrawn_at: null,
    });
    return {
      channel: email ? "email" : "sms",
      sent_to: email
        ? `${contact[0]}***${contact.slice(contact.lastIndexOf("@"))}`
        : `${contact.slice(0, 4)} *** ${contact.slice(-3)}`,
      expires_at,
    };
  }

  /** DELETE /designer/clients/{id}/consent: a link nobody answered is cancelled. */
  cancelConsent(designer: string, clientId: string): void {
    this.requireDesigner(designer);
    this.mine(designer, clientId);
    for (const k of this.consents.values()) {
      if (k.client_id === clientId && k.decision === null) {
        k.decision = "cancelled";
        k.decided_at = new Date().toISOString();
      }
    }
  }

  private consentOfToken(token: string): MockConsent {
    if (token === "demo-consent" && !this.consents.has(token)) {
      const first = this.clients.find((c) => c.origin === "manual");
      if (!first) throw new MockApiError("not_found", "Not found", 404);
      this.consents.set(token, {
        client_id: first.id,
        designer: first.owner,
        channel: "email",
        measures: ["bust", "waist", "hip", "shoulder"],
        created_at: new Date().toISOString(),
        expires_at: new Date(
          Date.now() + CONSENT_DAYS * 86_400_000,
        ).toISOString(),
        decision: null,
        decided_at: null,
        answered_by: null,
        withdrawn_at: null,
      });
    }
    const k = this.consents.get(token);
    if (!k) throw new MockApiError("not_found", "Not found", 404);
    return k;
  }

  /** POST /client-consent/open: `demo-consent` opens a fresh ask on the first client in the book. */
  consentView(token: string): ClientConsentLink {
    const k = this.consentOfToken(token);
    const state = this.consentState(k);
    const client = this.clients.find((c) => c.id === k.client_id);
    const designer = this.host.accountByUsername(k.designer);
    const live = state === "pending" || state === "granted";
    return {
      state:
        state === "pending" ? "open" : (state as ClientConsentLink["state"]),
      client_name: client?.name ?? "",
      designer: {
        username: designer.username,
        display_name: designer.display_name,
      },
      measures: live ? k.measures : [],
      purposes: live ? ["keep", "make", "copy"] : [],
      text_version: CONSENT_TEXT_VERSION,
      expires_at: k.expires_at,
      decided_at: k.decided_at,
      answered_by: k.answered_by,
    };
  }

  /** POST /client-consent/decision: agree, decline or withdraw, with the same rules as the API. */
  consentDecide(
    token: string,
    body: {
      decision?: string;
      text_version?: string;
      age_band?: string;
      answered_by?: string;
    },
  ): ClientConsentLink {
    const k = this.consentOfToken(token);
    const state = this.consentState(k);
    const decision = body.decision;
    if (decision === "withdraw") {
      if (state !== "granted") {
        throw new MockApiError(
          "consent_not_granted",
          "Only an agreement given from this link can be withdrawn",
          409,
          { state },
        );
      }
      k.withdrawn_at = new Date().toISOString();
      this.eraseClient(k.client_id);
      return this.consentView(token);
    }
    if (decision !== "agree" && decision !== "decline") {
      throw new MockApiError(
        "validation_failed",
        "decision must be agree, decline or withdraw",
        422,
      );
    }
    if (state === "granted" || state === "declined" || state === "withdrawn") {
      throw new MockApiError(
        "consent_already_decided",
        "This link has already been used",
        409,
        { state },
      );
    }
    if (state === "expired") {
      throw new MockApiError(
        "consent_link_expired",
        "This link is no longer active. Ask for a new one",
        410,
      );
    }
    if (body.text_version !== CONSENT_TEXT_VERSION) {
      throw new MockApiError(
        "consent_text_changed",
        "The text you saw has changed. Reload the page and read it again",
        409,
      );
    }
    const band = body.age_band;
    const by = body.answered_by;
    if (!(
      (band === "18_plus" && by === "self") ||
      (band === "13_17" && by === "parent") ||
      (band === "under_13" && (by === "self" || by === "parent"))
    )) {
      throw new MockApiError(
        "validation_failed",
        "Check the age and who is answering",
        422,
      );
    }
    if (band === "under_13" && decision === "agree") {
      throw new MockApiError(
        "consent_age_not_allowed",
        "Apparule does not keep measurements for anyone under 13",
        422,
      );
    }
    k.decision = decision === "agree" ? "granted" : "declined";
    k.decided_at = new Date().toISOString();
    k.answered_by = by as "self" | "parent";
    if (k.decision === "declined") this.eraseClient(k.client_id);
    return this.consentView(token);
  }

  checkWeight(kg: number) {
    if (!Number.isFinite(kg) || kg < 25 || kg > 300) {
      throw new MockApiError(
        "validation_failed",
        "Weight must be 25-300 kg",
        422,
      );
    }
  }

  setWeight(sessionId: string, kg: number) {
    this.checkWeight(kg);
    this.weights.set(sessionId, Math.round(kg * 10) / 10);
  }

  /** The client's notification of a designer's request or stop (R5). */
  private tell(
    to: Account,
    designer: string,
    kind: Notification["kind"],
    text: string,
  ) {
    this.host.notifications.unshift({
      id: id("ntf"),
      account_id: to.id,
      kind,
      payload_ref: designer,
      text,
      actor: { username: designer, avatar_url: null },
      thumb_url: null,
      read_at: null,
      created_at: new Date().toISOString(),
    });
  }

  private copies = new Map<string, MockCopy>();

  /** POST /designer/clients/{id}/copy: the mock keeps the link instead of sending it. */
  sendCopy(
    designer: string,
    clientId: string,
    body: { consent_confirmed?: boolean },
  ): ClientCopySent {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    const agreed = this.requireConsent(c.id);
    if (!agreed && body.consent_confirmed !== true) {
      throw new MockApiError(
        "validation_failed",
        "Confirm that your client agreed to receive their measurements",
        422,
      );
    }
    const contact = c.contact.trim();
    const email = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(contact);
    const phone = /^\+[\d\s().-]{8,18}$/.test(contact);
    if (!email && !phone) {
      throw new MockApiError(
        "validation_failed",
        contact
          ? "The contact must be an email address or a phone number with its country code"
          : "Save an email address or a phone number with its country code for this client first",
        422,
      );
    }
    const sent = this.detail(designer, clientId);
    if (sent.latest.length === 0) {
      throw new MockApiError(
        "nothing_to_send",
        "Take measurements for this client before sending their copy",
        409,
      );
    }
    const expires_at = new Date(
      Date.now() + COPY_DAYS * 86_400_000,
    ).toISOString();
    this.copies.set(`copy-${id("tok")}`, {
      client_id: c.id,
      designer,
      expires_at,
      stopped: false,
      revoked: false,
      measurements: sent.latest.map((m) => ({
        name: m.name,
        value_cm: m.value_cm,
      })),
      measured_at: sent.measured_at,
    });
    return {
      channel: email ? "email" : "sms",
      sent_to: email
        ? `${contact[0]}***${contact.slice(contact.lastIndexOf("@"))}`
        : `${contact.slice(0, 4)} *** ${contact.slice(-3)}`,
      expires_at,
    };
  }

  private copyOf(token: string): MockCopy {
    const copy = this.copies.get(token);
    if (!copy) throw new MockApiError("not_found", "Not found", 404);
    return copy;
  }

  /** POST /client-copy/open: `demo-copy` always opens on the first client in the book. */
  copyView(token: string): ClientCopy {
    if (token === "demo-copy" && !this.copies.has(token)) {
      const first = this.clients.find((c) => c.origin === "manual");
      if (!first) throw new MockApiError("not_found", "Not found", 404);
      const latest = this.detail(first.owner, first.id);
      this.copies.set(token, {
        client_id: first.id,
        designer: first.owner,
        expires_at: new Date(Date.now() + COPY_DAYS * 86_400_000).toISOString(),
        stopped: false,
        revoked: false,
        measurements: latest.latest.map((m) => ({
          name: m.name,
          value_cm: m.value_cm,
        })),
        measured_at: latest.measured_at,
      });
    }
    const copy = this.copyOf(token);
    const name = this.clients.find((c) => c.id === copy.client_id)?.name ?? "";
    const designer = this.host.accountByUsername(copy.designer);
    const state = copy.stopped
      ? "stopped"
      : copy.revoked || Date.parse(copy.expires_at) <= Date.now()
        ? "expired"
        : "open";
    return {
      state,
      client_name: name,
      designer: {
        username: designer.username,
        display_name: designer.display_name,
      },
      expires_at: copy.expires_at,
      measured_at: state === "open" ? copy.measured_at : null,
      measurements: state === "open" ? copy.measurements : [],
    };
  }

  /** DELETE /designer/clients/{id}/copy: every link sent for the client reads as expired. */
  revokeCopies(designer: string, clientId: string): void {
    this.requireDesigner(designer);
    this.mine(designer, clientId);
    for (const copy of this.copies.values()) {
      if (copy.client_id === clientId) copy.revoked = true;
    }
  }

  /** POST /client-copy/opt-out: every link to the same contact stops with it. */
  copyOptOut(token: string): ClientCopy {
    const copy = this.copyOf(token);
    const contact = this.clients.find((c) => c.id === copy.client_id)?.contact;
    for (const other of this.copies.values()) {
      const same =
        this.clients.find((c) => c.id === other.client_id)?.contact === contact;
      if (same) other.stopped = true;
    }
    return this.copyView(token);
  }

  requestShare(designer: string, clientId: string, username: string) {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    const name = username.trim().replace(/^@/, "").toLowerCase();
    const target = this.host.accounts.find(
      (a) => a.username.toLowerCase() === name,
    );
    if (!target || target.username === designer || target.age_band === null) {
      throw new MockApiError(
        "validation_failed",
        "No Apparule account has that username",
        422,
      );
    }
    const cur = this.shareOf(c.id);
    if (cur && (cur.status === "active" || cur.status === "pending")) {
      throw new MockApiError(
        "already_linked",
        "This client is already linked to an Apparule account",
        409,
      );
    }
    this.shares = this.shares.filter((s) => s.id !== cur?.id);
    if (
      this.shares.some(
        (s) => s.designer === designer && s.account === target.username,
      )
    ) {
      throw new MockApiError(
        "already_linked",
        "That account is already linked to another client in your book",
        409,
      );
    }
    this.shares.push({
      id: id("sh"),
      client_id: c.id,
      designer,
      account: target.username,
      status: "pending",
      requested_by: "designer",
      consented_at: null,
      revoked_at: null,
      created_at: new Date().toISOString(),
    });
    this.tell(
      target,
      designer,
      "measurement_share_request",
      `${designer} asked to see your measurements`,
    );
    return this.detail(designer, c.id);
  }

  stopShare(designer: string, clientId: string) {
    this.requireDesigner(designer);
    const c = this.mine(designer, clientId);
    const sh = this.shareOf(c.id);
    if (!sh) throw new MockApiError("not_found", "Not found", 404);
    const wasActive = sh.status === "active";
    if (sh.status === "active" || sh.status === "pending") {
      sh.status = "revoked";
      sh.revoked_at = new Date().toISOString();
    }
    if (wasActive) {
      this.tell(
        this.host.accountByUsername(sh.account),
        designer,
        "measurement_share_revoked",
        `${designer} stopped reading your measurements`,
      );
    }
    return this.detail(designer, clientId);
  }

  // -- the client's side ---------------------------------------------------

  private minorCheck(username: string) {
    if (this.host.accountByUsername(username).age_band === null) {
      throw new MockApiError(
        "minor_cannot_share",
        "Answer the age question before sharing measurements with a designer",
        403,
      );
    }
  }

  private myView(sh: MockShare): MeasurementShare {
    const d = this.host.accountByUsername(sh.designer);
    return {
      id: sh.id,
      status: sh.status,
      requested_by: sh.requested_by,
      username: d.username,
      display_name: d.display_name,
      avatar_url: d.avatar_url ?? null,
      consented_at: sh.consented_at,
      revoked_at: sh.revoked_at,
      created_at: sh.created_at,
    };
  }

  myShares(username: string): MeasurementShare[] {
    return this.shares
      .filter((s) => s.account === username)
      .map((s) => this.myView(s))
      .sort((a, b) => b.created_at.localeCompare(a.created_at));
  }

  shareWith(username: string, designer: string): MeasurementShare {
    this.minorCheck(username);
    const name = designer.trim().replace(/^@/, "").toLowerCase();
    const d = this.host.accounts.find((a) => a.username.toLowerCase() === name);
    if (!d || !d.designer.enabled || d.username === username) {
      throw new MockApiError(
        "validation_failed",
        "No designer has that username",
        422,
      );
    }
    const cur = this.shares.find(
      (s) => s.designer === d.username && s.account === username,
    );
    const now = new Date().toISOString();
    if (cur) {
      if (cur.status !== "active") {
        cur.status = "active";
        cur.consented_at = now;
        cur.revoked_at = null;
      }
      return this.myView(cur);
    }
    const me = this.host.accountByUsername(username);
    const c: MockClient = {
      id: id("cl"),
      owner: d.username,
      name: me.display_name || me.username,
      contact: "",
      notes: "",
      template: me.measurement_template ?? "women",
      origin: "shared",
      source: username,
      created_at: now,
      updated_at: now,
    };
    this.clients.push(c);
    const sh: MockShare = {
      id: id("sh"),
      client_id: c.id,
      designer: d.username,
      account: username,
      status: "active",
      requested_by: "client",
      consented_at: now,
      revoked_at: null,
      created_at: now,
    };
    this.shares.push(sh);
    return this.myView(sh);
  }

  private myShare(username: string, shareId: string): MockShare {
    const sh = this.shares.find(
      (s) => s.id === shareId && s.account === username,
    );
    if (!sh) throw new MockApiError("not_found", "Not found", 404);
    return sh;
  }

  accept(username: string, shareId: string): MeasurementShare {
    this.minorCheck(username);
    const sh = this.myShare(username, shareId);
    if (sh.status === "active") return this.myView(sh);
    if (sh.status !== "pending") {
      throw new MockApiError(
        "invalid_transition",
        "That request is no longer open",
        409,
      );
    }
    sh.status = "active";
    sh.consented_at = new Date().toISOString();
    return this.myView(sh);
  }

  revoke(username: string, shareId: string) {
    const sh = this.myShare(username, shareId);
    if (sh.status === "pending" || sh.status === "active") {
      sh.status = sh.status === "pending" ? "declined" : "revoked";
      sh.revoked_at = new Date().toISOString();
    }
  }
}
