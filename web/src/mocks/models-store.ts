// Models mock store: the TEST_MODE stand-in for account roles, model
// portfolios, bookings and model tags. A module singleton beside the main
// store. Minors are never listed or bookable.
import type { Page } from "@/lib/api";
import type { AccountRole } from "@/models/entities/account";
import type {
  BookingSide,
  BookingState,
  BookingWrite,
  ModelBooking,
  ModelProfile,
  ModelProfileWrite,
  ModelSizes,
  ModelSummary,
  MyModelProfile,
  PortfolioItem,
  PortfolioWrite,
} from "@/models/entities/modelling";
import { MAX_MODEL_TAGS } from "@/models/entities/modelling";
import type { Post } from "@/models/entities/post";
import type { AccountRef } from "@/models/entities/reel";
import { uuid } from "@/lib/uuid";
import { MockApiError } from "./http";
import { getLiveStore } from "./live-store";
import { modelTagRegistry, SEED_MODEL_TAGS } from "./model-tags";
import { getStore } from "./store";
import { landingAsset, publicAsset } from "@/lib/public-asset";

const KEY = Symbol.for("apparule.mock-models-store");
const DAY = 86_400_000;

interface ModelRecord {
  username: string;
  headline: string;
  bio: string;
  height_cm: number | null;
  sizes: ModelSizes;
  city: string | null;
  bookable: boolean;
  rate_note: string;
  portfolio: PortfolioItem[];
  /** When the profile last changed; a seed reads as set up a month ago. */
  updated_at?: string;
}

interface Booking {
  id: string;
  model: string;
  requester: string;
  event_id: string | null;
  starts_on: string;
  ends_on: string;
  note: string;
  rate_offer_minor: number | null;
  currency: string | null;
  state: BookingState;
  created_at: string;
  responded_at: string | null;
}

/** People this store seeds that the main store has no account for. */
interface Extra {
  username: string;
  display_name: string;
  avatar_url: string;
  minor?: boolean;
}

const EXTRAS: Extra[] = [
  {
    username: "lola.adebayo",
    display_name: "Lola Adebayo",
    avatar_url: landingAsset("/landing/gele-portrait.w480.webp"),
  },
  {
    username: "kunle.fashola",
    display_name: "Kunle Fashola",
    avatar_url: publicAsset("/reels/avatar-chinedu.ok.jpg"),
  },
  {
    username: "dami.junior",
    display_name: "Dami Junior",
    avatar_url: publicAsset("/reels/avatar-kemi.asoebi.jpg"),
    minor: true,
  },
];

const PICS = [
  publicAsset("/demo/outfit-w00.jpg"),
  publicAsset("/demo/outfit-w01.jpg"),
  publicAsset("/demo/outfit-w05.jpg"),
  publicAsset("/demo/outfit-w06.jpg"),
  publicAsset("/demo/outfit-w10.jpg"),
  publicAsset("/demo/outfit-w13.jpg"),
  publicAsset("/demo/outfit-w14.jpg"),
  publicAsset("/demo/outfit-w15.jpg"),
  publicAsset("/demo/outfit-w16.jpg"),
  publicAsset("/demo/outfit-w17.jpg"),
  publicAsset("/demo/outfit-w18.jpg"),
  publicAsset("/demo/outfit-w19.jpg"),
  landingAsset("/landing/look-ankara-suit.w960.webp"),
  landingAsset("/landing/look-kaftan.w960.webp"),
  landingAsset("/landing/look-red-carpet.w960.webp"),
  landingAsset("/landing/couple-agbada.w960.webp"),
];

const isoDay = (ms: number) => new Date(ms).toISOString().slice(0, 10);

function portfolio(
  username: string,
  rows: [PortfolioItem["kind"], string, number, number][],
): PortfolioItem[] {
  return rows.map(([kind, title, daysAgo, pic], index) => ({
    id: `pf-${username}-${index + 1}`,
    kind,
    title,
    occurred_on: isoDay(Date.now() - daysAgo * DAY),
    event_id: null,
    media_id: null,
    media_url: PICS[pic % PICS.length],
    created_at: new Date(Date.now() - daysAgo * DAY).toISOString(),
  }));
}

function seedRecords(): ModelRecord[] {
  return [
    {
      username: "ada.eze",
      headline: "Runway and editorial",
      bio: "Lagos based. Walks for atelier shows and shoots ankara editorials.",
      height_cm: 178,
      sizes: { bust_cm: 86, waist_cm: 66, hip_cm: 92, shoe_eu: 40, dress: "8" },
      city: "Lagos",
      bookable: true,
      rate_note: "Day rate on request",
      portfolio: portfolio("ada.eze", [
        ["walk", "Atelier spring show", 40, 0],
        ["shoot", "Ankara lookbook", 75, 1],
        ["walk", "Bridal showcase", 120, 2],
        ["shoot", "Gele editorial", 200, 3],
      ]),
    },
    {
      username: "funmi.b",
      headline: "Commercial and bridal",
      bio: "Fitting and lookbook work for made-to-measure labels.",
      height_cm: 172,
      sizes: {
        bust_cm: 90,
        waist_cm: 70,
        hip_cm: 96,
        shoe_eu: 39,
        dress: "10",
      },
      city: "Lagos",
      bookable: true,
      rate_note: "",
      portfolio: portfolio("funmi.b", [
        ["shoot", "Bridal collection", 30, 4],
        ["walk", "Festival runway", 90, 5],
        ["shoot", "Aso oke campaign", 150, 6],
      ]),
    },
    {
      username: "chidi.n",
      headline: "Menswear fit model",
      bio: "Tailoring, agbada and casual lines.",
      height_cm: 186,
      sizes: { bust_cm: 100, waist_cm: 82, hip_cm: 99, shoe_eu: 44 },
      city: "Enugu",
      bookable: true,
      rate_note: "Half and full day rates",
      portfolio: portfolio("chidi.n", [
        ["shoot", "Agbada lookbook", 20, 7],
        ["walk", "Menswear night", 60, 8],
      ]),
    },
    {
      username: "zainab.k",
      headline: "Editorial and street",
      bio: "Abuja based, available for travel.",
      height_cm: 175,
      sizes: { bust_cm: 84, waist_cm: 64, hip_cm: 90, shoe_eu: 40, dress: "8" },
      city: "Abuja",
      bookable: true,
      rate_note: "",
      portfolio: portfolio("zainab.k", [
        ["shoot", "Street edit", 15, 9],
        ["walk", "Abuja runway", 100, 10],
        ["shoot", "Kaftan story", 130, 13],
      ]),
    },
    {
      username: "emeka.u",
      headline: "Runway",
      bio: "Taking a break from bookings.",
      height_cm: 189,
      sizes: { waist_cm: 80, shoe_eu: 45 },
      city: "Lagos",
      bookable: false,
      rate_note: "",
      portfolio: portfolio("emeka.u", [["walk", "Menswear runway", 80, 11]]),
    },
    {
      username: "tola.mak",
      headline: "Natural hair and beauty",
      bio: "Ibadan based. Beauty, hair and jewellery shoots.",
      height_cm: 168,
      sizes: { bust_cm: 88, waist_cm: 68, hip_cm: 94, shoe_eu: 38 },
      city: "Ibadan",
      bookable: true,
      rate_note: "",
      portfolio: portfolio("tola.mak", [
        ["shoot", "Beauty campaign", 25, 12],
        ["shoot", "Jewellery story", 70, 14],
      ]),
    },
    {
      username: "lola.adebayo",
      headline: "Plus size and curve",
      bio: "Lookbooks and runway for inclusive sizing.",
      height_cm: 170,
      sizes: {
        bust_cm: 108,
        waist_cm: 92,
        hip_cm: 118,
        shoe_eu: 40,
        dress: "18",
      },
      city: "London",
      bookable: true,
      rate_note: "Rates on request",
      portfolio: portfolio("lola.adebayo", [
        ["walk", "Curve runway", 50, 15],
        ["shoot", "Lookbook", 110, 0],
      ]),
    },
    {
      username: "kunle.fashola",
      headline: "Menswear and tailoring",
      bio: "Suits, agbada and everyday wear.",
      height_cm: 182,
      sizes: { bust_cm: 98, waist_cm: 80, hip_cm: 98, shoe_eu: 43 },
      city: "Accra",
      bookable: true,
      rate_note: "",
      portfolio: portfolio("kunle.fashola", [
        ["shoot", "Suit campaign", 35, 5],
      ]),
    },
    {
      username: "dami.junior",
      headline: "Junior model",
      bio: "",
      height_cm: 160,
      sizes: {},
      city: "Lagos",
      bookable: true,
      rate_note: "",
      portfolio: portfolio("dami.junior", [
        ["shoot", "School lookbook", 10, 1],
      ]),
    },
  ];
}

const SEEDED_MODELS = [
  "ada.eze",
  "funmi.b",
  "chidi.n",
  "zainab.k",
  "emeka.u",
  "tola.mak",
  "lola.adebayo",
  "kunle.fashola",
  "dami.junior",
];

export class ModelsStore {
  roles = new Map<string, Set<AccountRole>>();
  records = new Map<string, ModelRecord>();
  bookings: Booking[] = [];
  /** `${postId}` → model usernames, in tag order. */
  tags = new Map<string, string[]>();

  constructor(readonly now: () => number = () => Date.now()) {
    for (const record of seedRecords()) {
      this.records.set(record.username, record);
    }
    for (const username of SEEDED_MODELS) {
      this.roles.set(username, new Set<AccountRole>(["model"]));
    }
    const today = this.now();
    const day = (n: number) => isoDay(today + n * DAY);
    const seed = (
      model: string,
      requester: string,
      from: number,
      to: number,
      state: BookingState,
      note: string,
      offer: [number, string] | null,
    ) =>
      this.bookings.push({
        id: `bk-${this.bookings.length + 1}`,
        model,
        requester,
        event_id: null,
        starts_on: day(from),
        ends_on: day(to),
        note,
        rate_offer_minor: offer?.[0] ?? null,
        currency: offer?.[1] ?? null,
        state,
        created_at: new Date(today - 2 * DAY).toISOString(),
        responded_at:
          state === "pending" ? null : new Date(today - DAY).toISOString(),
      });
    seed("ada.eze", "amara.designs", 20, 20, "accepted", "Spring fitting.", [
      60_000_00,
      "NGN",
    ]);
    seed(
      "ada.eze",
      "maisonbisi",
      30,
      31,
      "pending",
      "Two day lookbook shoot.",
      null,
    );
    seed("funmi.b", "amara.designs", 14, 15, "pending", "Bridal fitting.", [
      45_000_00,
      "NGN",
    ]);
    seed("tola.mak", "tunde.o", 25, 25, "declined", "Beauty edit.", null);
    for (const [postId, names] of Object.entries(SEED_MODEL_TAGS)) {
      this.tags.set(postId, [...names]);
    }
    this.publishTags();
  }

  // -- people ---------------------------------------------------------------

  private extra(username: string): Extra | undefined {
    return EXTRAS.find((e) => e.username === username);
  }

  private accountOf(username: string) {
    return getStore().accounts.find((a) => a.username === username);
  }

  /** The account's age band: a seeded extra reads as 13 to 17 when flagged. */
  private minor(username: string): boolean {
    const extra = this.extra(username);
    if (extra) return extra.minor === true;
    return this.accountOf(username)?.age_band === "13_17";
  }

  private adult(username: string): boolean {
    const extra = this.extra(username);
    if (extra) return extra.minor !== true;
    const band = this.accountOf(username)?.age_band;
    return band === "18_plus" || band === undefined;
  }

  person(username: string): AccountRef {
    const extra = this.extra(username);
    if (extra) {
      return {
        id: `acc-${username}`,
        username,
        display_name: extra.display_name,
        avatar_url: extra.avatar_url,
        is_designer: false,
        verified: false,
      };
    }
    const account = this.accountOf(username);
    if (!account) throw new MockApiError("not_found", "Account not found", 404);
    const designer = getStore().designerByUsername(username);
    return {
      id: account.id,
      username,
      display_name: designer?.display_name ?? account.display_name,
      avatar_url: account.avatar_url,
      is_designer: designer !== undefined,
      verified: designer?.verified ?? false,
    };
  }

  private blocked(a: string, b: string): boolean {
    if (a === b) return false;
    try {
      return getStore().blockedEither(a, b);
    } catch {
      return false;
    }
  }

  private isDesigner(username: string): boolean {
    return getStore().designerByUsername(username) !== undefined;
  }

  // -- roles ----------------------------------------------------------------

  rolesOf(username: string): AccountRole[] {
    return [...(this.roles.get(username) ?? [])].sort();
  }

  hasRole(username: string, role: AccountRole): boolean {
    return this.roles.get(username)?.has(role) ?? false;
  }

  enableRole(username: string, role: AccountRole): AccountRole[] {
    if (!["organiser", "model", "press", "buyer"].includes(role)) {
      throw new MockApiError("validation_failed", "Unknown role", 422);
    }
    const account = this.accountOf(username);
    if (!account) throw new MockApiError("not_found", "Account not found", 404);
    if (role !== "model" && account.age_band !== "18_plus") {
      if (account.age_band !== undefined) {
        throw new MockApiError(
          "age_band",
          "Organiser accounts are for people aged 18 and over",
          403,
        );
      }
    }
    const set = this.roles.get(username) ?? new Set<AccountRole>();
    set.add(role);
    this.roles.set(username, set);
    if (role === "model" && !this.records.has(username)) {
      this.records.set(username, {
        username,
        headline: "",
        bio: "",
        height_cm: null,
        sizes: {},
        city: account.profile_location?.city ?? null,
        bookable: true,
        rate_note: "",
        portfolio: [],
      });
    }
    return this.rolesOf(username);
  }

  disableRole(username: string, role: AccountRole): AccountRole[] {
    this.roles.get(username)?.delete(role);
    if (role === "model") this.dropModelTags(username);
    return this.rolesOf(username);
  }

  // -- profiles -------------------------------------------------------------

  private requireModel(username: string): ModelRecord {
    const record = this.records.get(username);
    if (!record || !this.hasRole(username, "model")) {
      throw new MockApiError(
        "model_required",
        "Turn on the Model role first",
        403,
      );
    }
    return record;
  }

  /** GET /me/model-profile: the API answers the same ModelProfile the public page reads. */
  mine(username: string): MyModelProfile {
    const record = this.requireModel(username);
    return {
      ...this.profileOf(username, username, record),
      rate_note: record.rate_note,
    };
  }

  saveMine(username: string, body: ModelProfileWrite): MyModelProfile {
    const record = this.requireModel(username);
    if (
      body.height_cm !== null &&
      body.height_cm !== undefined &&
      (!Number.isInteger(body.height_cm) ||
        body.height_cm < 120 ||
        body.height_cm > 230)
    ) {
      throw new MockApiError(
        "validation_failed",
        "Height must be between 120 and 230 cm",
        422,
        { field: "height_cm" },
      );
    }
    if ((body.headline ?? "").length > 80) {
      throw new MockApiError("validation_failed", "Headline is too long", 422, {
        field: "headline",
      });
    }
    record.headline = (body.headline ?? "").trim();
    record.bio = (body.bio ?? "").trim();
    record.height_cm = body.height_cm ?? null;
    record.sizes = { ...body.sizes };
    record.city = body.city?.trim() || null;
    record.bookable = body.bookable !== false;
    record.rate_note = (body.rate_note ?? "").trim();
    record.updated_at = new Date().toISOString();
    return this.mine(username);
  }

  addPortfolio(username: string, body: PortfolioWrite): PortfolioItem {
    const record = this.requireModel(username);
    if (
      (body.kind !== "walk" && body.kind !== "shoot") ||
      !body.title?.trim() ||
      !/^\d{4}-\d{2}-\d{2}$/.test(body.occurred_on ?? "")
    ) {
      throw new MockApiError(
        "validation_failed",
        "Add a kind, a title and a date",
        422,
      );
    }
    const item: PortfolioItem = {
      id: uuid(),
      kind: body.kind,
      title: body.title.trim(),
      occurred_on: body.occurred_on,
      event_id: body.event_id ?? null,
      media_id: body.media_id ?? null,
      media_url:
        body.media_url ?? PICS[(record.portfolio.length * 3 + 2) % PICS.length],
      created_at: new Date().toISOString(),
    };
    record.portfolio.unshift(item);
    return structuredClone(item);
  }

  removePortfolio(username: string, id: string): void {
    const record = this.requireModel(username);
    const index = record.portfolio.findIndex((p) => p.id === id);
    if (index < 0) throw new MockApiError("not_found", "Not found", 404);
    record.portfolio.splice(index, 1);
  }

  /** A model who is a minor, blocked from the viewer or without the role is not visible. */
  private visible(viewer: string, username: string): ModelRecord | null {
    const record = this.records.get(username);
    if (!record || !this.hasRole(username, "model")) return null;
    if (this.minor(username)) return null;
    if (this.blocked(viewer, username)) return null;
    return record;
  }

  private canBook(viewer: string, record: ModelRecord): boolean {
    if (!record.bookable || viewer === record.username) return false;
    if (!this.adult(viewer)) return false;
    return this.isDesigner(viewer) || this.hasRole(viewer, "organiser");
  }

  list(
    viewer: string,
    filter: { q?: string; city?: string },
    url: URL,
  ): Page<ModelSummary> {
    const q = filter.q?.trim().toLowerCase() ?? "";
    const city = filter.city?.trim().toLowerCase() ?? "";
    const rows: ModelSummary[] = [];
    for (const record of this.records.values()) {
      if (!this.visible(viewer, record.username)) continue;
      const person = this.person(record.username);
      if (
        q &&
        !`${person.display_name} ${person.username} ${record.headline} ${record.city ?? ""}`
          .toLowerCase()
          .includes(q)
      ) {
        continue;
      }
      if (city && (record.city ?? "").toLowerCase() !== city) continue;
      rows.push({
        person,
        headline: record.headline,
        city: record.city,
        height_cm: record.height_cm,
        bookable: record.bookable,
        cover_url: record.portfolio[0]?.media_url ?? person.avatar_url,
        walks_count: record.portfolio.filter((p) => p.kind === "walk").length,
        shoots_count: record.portfolio.filter((p) => p.kind !== "walk").length,
      });
    }
    rows.sort((a, b) =>
      a.person.display_name.localeCompare(b.person.display_name),
    );
    return paginateRows(rows, url);
  }

  get(viewer: string, username: string): ModelProfile {
    const record = this.visible(viewer, username);
    if (!record) throw new MockApiError("not_found", "Model not found", 404);
    return this.profileOf(viewer, username, record);
  }

  private profileOf(
    viewer: string,
    username: string,
    record: ModelRecord,
  ): ModelProfile {
    const walks = record.portfolio.filter((p) => p.kind === "walk").length;
    return structuredClone({
      person: this.person(username),
      headline: record.headline,
      bio: record.bio,
      height_cm: record.height_cm,
      sizes: record.sizes,
      city: record.city,
      bookable: record.bookable,
      rate_note: record.rate_note,
      walks_count: walks,
      shoots_count: record.portfolio.length - walks,
      portfolio: record.portfolio,
      tagged_posts_count: this.taggedPostIds(username).length,
      my_booking_open: viewer !== username && this.canBook(viewer, record),
      updated_at:
        record.updated_at ?? new Date(Date.now() - 30 * DAY).toISOString(),
    });
  }

  private taggedPostIds(username: string): string[] {
    return [...this.tags.entries()]
      .filter(([, names]) => names.includes(username))
      .map(([postId]) => postId);
  }

  taggedPosts(viewer: string, username: string, url: URL): Page<Post> {
    if (!this.visible(viewer, username)) {
      throw new MockApiError("not_found", "Model not found", 404);
    }
    const posts: Post[] = [];
    for (const postId of this.taggedPostIds(username)) {
      try {
        posts.push(getStore().post(postId, viewer));
      } catch {
        // a post the viewer cannot see is left out
      }
    }
    posts.sort(
      (a, b) =>
        new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
    );
    return paginateRows(posts, url);
  }

  // -- bookings -------------------------------------------------------------

  private overlaps(
    model: string,
    from: string,
    to: string,
    except?: string,
  ): boolean {
    return this.bookings.some(
      (b) =>
        b.model === model &&
        b.state === "accepted" &&
        b.id !== except &&
        b.starts_on <= to &&
        from <= b.ends_on,
    );
  }

  private eventOf(id: string | null, viewer: string) {
    if (!id) return null;
    try {
      const event = getLiveStore().event(viewer, id);
      return { id: event.id, title: event.title };
    } catch {
      return null;
    }
  }

  private view(b: Booking, viewer: string): ModelBooking {
    return {
      id: b.id,
      state: b.state,
      starts_on: b.starts_on,
      ends_on: b.ends_on,
      note: b.note,
      rate_offer_minor: b.rate_offer_minor,
      currency: b.currency,
      model: this.person(b.model),
      requester: this.person(b.requester),
      event: this.eventOf(b.event_id, viewer),
      created_at: b.created_at,
    };
  }

  createBooking(
    viewer: string,
    modelUsername: string,
    body: BookingWrite,
  ): ModelBooking {
    const record = this.visible(viewer, modelUsername);
    if (!record) throw new MockApiError("not_found", "Model not found", 404);
    if (viewer === modelUsername) {
      throw new MockApiError("forbidden", "You cannot book yourself", 403);
    }
    if (!this.isDesigner(viewer) && !this.hasRole(viewer, "organiser")) {
      throw new MockApiError(
        "booker_required",
        "Only designers and organisers can book a model",
        403,
      );
    }
    if (!this.adult(viewer)) {
      throw new MockApiError(
        "age_band",
        "Booking is for accounts aged 18 and over",
        403,
      );
    }
    if (!record.bookable) {
      throw new MockApiError(
        "not_bookable",
        "This model is not taking bookings",
        409,
      );
    }
    const starts = body.starts_on;
    const ends = body.ends_on ?? body.starts_on;
    const date = /^\d{4}-\d{2}-\d{2}$/;
    if (!date.test(starts ?? "") || !date.test(ends)) {
      throw new MockApiError("validation_failed", "Pick the dates", 422, {
        field: "starts_on",
      });
    }
    if (starts < isoDay(this.now())) {
      throw new MockApiError("date_in_past", "Pick a date in the future", 422, {
        field: "starts_on",
      });
    }
    if (ends < starts) {
      throw new MockApiError(
        "validation_failed",
        "The end date comes before the start",
        422,
        { field: "ends_on" },
      );
    }
    if (this.overlaps(modelUsername, starts, ends)) {
      throw new MockApiError(
        "date_taken",
        "This model is booked on those dates",
        409,
      );
    }
    if (
      this.bookings.some(
        (b) =>
          b.model === modelUsername &&
          b.requester === viewer &&
          b.state === "pending" &&
          b.starts_on === starts &&
          b.ends_on === ends,
      )
    ) {
      throw new MockApiError(
        "booking_exists",
        "You already asked for these dates",
        409,
      );
    }
    if (body.rate_offer_minor != null && !body.currency) {
      throw new MockApiError("validation_failed", "Name the currency", 422, {
        field: "currency",
      });
    }
    const booking: Booking = {
      id: uuid(),
      model: modelUsername,
      requester: viewer,
      event_id: body.event_id ?? null,
      starts_on: starts,
      ends_on: ends,
      note: (body.note ?? "").trim(),
      rate_offer_minor: body.rate_offer_minor ?? null,
      currency: body.currency ?? null,
      state: "pending",
      created_at: new Date(this.now()).toISOString(),
      responded_at: null,
    };
    this.bookings.unshift(booking);
    return this.view(booking, viewer);
  }

  myBookings(
    viewer: string,
    side: BookingSide,
    state: BookingState | null,
    url: URL,
  ): Page<ModelBooking> {
    const rows = this.bookings
      .filter((b) => (side === "model" ? b.model : b.requester) === viewer)
      .filter((b) => state === null || b.state === state)
      .filter(
        (b) => !this.blocked(viewer, side === "model" ? b.requester : b.model),
      )
      .sort((a, b) => a.starts_on.localeCompare(b.starts_on))
      .map((b) => this.view(b, viewer));
    return paginateRows(rows, url);
  }

  private booking(id: string): Booking {
    const found = this.bookings.find((b) => b.id === id);
    if (!found) throw new MockApiError("not_found", "Booking not found", 404);
    return found;
  }

  respond(viewer: string, id: string, accept: boolean): ModelBooking {
    const b = this.booking(id);
    if (b.model !== viewer) {
      throw new MockApiError("forbidden", "Only the model can answer", 403);
    }
    if (b.state !== "pending") {
      throw new MockApiError("conflict", "Already answered", 409);
    }
    if (accept && this.overlaps(b.model, b.starts_on, b.ends_on, b.id)) {
      throw new MockApiError(
        "date_taken",
        "You are booked on those dates",
        409,
      );
    }
    b.state = accept ? "accepted" : "declined";
    b.responded_at = new Date(this.now()).toISOString();
    return this.view(b, viewer);
  }

  cancel(viewer: string, id: string): ModelBooking {
    const b = this.booking(id);
    if (b.model !== viewer && b.requester !== viewer) {
      throw new MockApiError("forbidden", "Not your booking", 403);
    }
    if (b.state !== "pending" && b.state !== "accepted") {
      throw new MockApiError("conflict", "Already closed", 409);
    }
    b.state = "cancelled";
    b.responded_at = new Date(this.now()).toISOString();
    return this.view(b, viewer);
  }

  // -- tags -----------------------------------------------------------------

  private publishTags() {
    const registry = modelTagRegistry();
    registry.clear();
    for (const [postId, names] of this.tags) {
      if (names.length > 0) {
        registry.set(
          postId,
          names.map((n) => this.person(n)),
        );
      }
    }
  }

  private dropModelTags(username: string) {
    for (const [postId, names] of this.tags) {
      this.tags.set(
        postId,
        names.filter((n) => n !== username),
      );
    }
    this.publishTags();
  }

  /** The people tagged in a post, as the post JSON carries them. */
  tagsOf(postId: string): AccountRef[] {
    return (this.tags.get(postId) ?? []).map((n) => this.person(n));
  }

  setTags(viewer: string, postId: string, usernames: string[]): AccountRef[] {
    const post = getStore().posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    if (post.designer.username !== viewer) {
      throw new MockApiError(
        "forbidden",
        "Only the author can tag models",
        403,
      );
    }
    const unique = [...new Set(usernames)];
    if (unique.length > MAX_MODEL_TAGS) {
      throw new MockApiError(
        "too_many_tags",
        `Tag up to ${MAX_MODEL_TAGS} models`,
        422,
      );
    }
    for (const name of unique) {
      if (!this.hasRole(name, "model") || !this.records.has(name)) {
        throw new MockApiError("not_a_model", `${name} is not a model`, 422);
      }
      if (this.minor(name)) {
        throw new MockApiError(
          "minor_model",
          "This account cannot be tagged",
          422,
        );
      }
      if (this.blocked(viewer, name)) {
        throw new MockApiError("blocked", "This account cannot be tagged", 422);
      }
    }
    this.tags.set(postId, unique);
    this.publishTags();
    return this.tagsOf(postId);
  }

  removeOwnTag(viewer: string, postId: string): void {
    const names = this.tags.get(postId);
    if (!names || !names.includes(viewer)) {
      throw new MockApiError("not_found", "You are not tagged here", 404);
    }
    this.tags.set(
      postId,
      names.filter((n) => n !== viewer),
    );
    this.publishTags();
  }

  /** Search for the tag picker: visible, adult models matching `q`, up to ten. */
  searchForTags(viewer: string, q: string): ModelSummary[] {
    return this.list(viewer, { q }, new URL("http://mock/?limit=10")).items;
  }
}

function paginateRows<T>(items: T[], url: URL): Page<T> {
  const limitRaw = Number(url.searchParams.get("limit") ?? "50");
  const limit = Math.min(
    Number.isFinite(limitRaw) && limitRaw > 0 ? Math.floor(limitRaw) : 50,
    100,
  );
  const cursor = url.searchParams.get("cursor");
  let offset = 0;
  if (cursor) {
    const parsed = Number(Buffer.from(cursor, "base64url").toString("utf8"));
    if (Number.isFinite(parsed) && parsed >= 0) offset = parsed;
  }
  const next = offset + limit;
  return {
    items: items.slice(offset, next),
    next_cursor:
      next < items.length
        ? Buffer.from(String(next), "utf8").toString("base64url")
        : null,
  };
}

type Global = typeof globalThis & { [KEY]?: ModelsStore };

export function getModelsStore(): ModelsStore {
  const g = globalThis as Global;
  g[KEY] ??= new ModelsStore();
  return g[KEY];
}

export function resetModelsStore(): ModelsStore {
  const g = globalThis as Global;
  g[KEY] = new ModelsStore();
  return g[KEY];
}
