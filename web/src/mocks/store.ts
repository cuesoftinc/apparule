// In-memory mock store — seeded with the canonical narrative, full CRUD,
// order-lifecycle transition rules, and snake_case error codes from the docs
// taxonomy. Module singleton (globalThis) so state is dev-persistent across
// HMR and shared by all route handlers.
import type {
  Account,
  CustomsItem,
  ShippingParcel,
  ShippingAddress,
  BankResolution,
  BlockedAccount,
  Comment,
  CommissionRequest,
  PayCheckout,
  DeclineReason,
  DesignerProfile,
  DisputeReason,
  Earnings,
  EarningsEntry,
  MeasurementSession,
  ModerationAction,
  ModerationActionInput,
  Notification,
  NotificationKind,
  NotificationPrefs,
  PrivacyPrefs,
  OrderMeasurement,
  OrderMeasurements,
  OrderStatus,
  ParentConsentLink,
  PayoutBanks,
  PausedDesigner,
  Post,
  PublicProfile,
  RatingSummary,
  Report,
  ReportReason,
  ReportSubjectKind,
  Review,
  ReviewPage,
  ReviewStatus,
  UnderReviewItem,
  SnapshotValue,
  StaffDispute,
  ThreadMessage,
  UserSummary,
} from "@/models";
import { PARENT_CONSENT_NOTICES, canTransition, rateTotal } from "@/models";
import { bodyChoiceOf } from "@/models/entities/account";
import { MANUAL_TEMPLATES } from "@/models/entities/measurement";
import { isLocale } from "@/i18n/config";
import type { MeasurementTemplate } from "@/models/entities/measurement";
import { CURRENCIES } from "@/lib/currencies.generated";
import { currencyExponent } from "@/lib/format";
import { currencyOfCountry } from "@/models/entities/reference";
import { MOCK_COUNTRIES } from "./countries";
import { ClientBook } from "./client-book";
import { MoneyOutcomes } from "./money-outcomes";
import { CloudRequests } from "./cloud-requests";
import { MockApiError } from "./http";
import { lessCertain, noteScan, readMeasurements } from "./photo-measures";
import { inCategory, type PostCategory } from "./post-category";
import { modelTagsFor } from "./model-tags";
import {
  feeRefunded,
  withOrderContract,
  withPaymentContract,
} from "./contract-defaults";
import {
  addressError,
  defaultCustoms,
  defaultParcel,
  duties,
  guessGarment,
  nextEvent,
  quoteRates,
  validateAddress,
  declaredTotal,
  validateCustoms,
  validateParcel,
} from "./shipping";
import {
  parentConsentAs,
  type ParentConsentFixture,
} from "./parent-consent-fixtures";
import { clearBodyLooks } from "./body-look";
import { clearRenames, recordRename } from "./renames";
import { seedChat, type ChatState } from "./messages-store";
import {
  seedStories,
  seedViews,
  sponsoredPostId,
  type StoryRow,
  type ViewRow,
} from "./stories";
import {
  daysAgo,
  seedAccounts,
  seedComments,
  seedDesigners,
  seedFollows,
  seedNotifications,
  seedOrders,
  seedPosts,
  seedReports,
  seedReviews,
  seedSessions,
  seedThreadMessages,
  seedLikes,
  seedSaves,
} from "./seed";
import { uuid } from "@/lib/uuid";
import { isReservedUsername } from "@/lib/reserved-usernames";

const USERNAME_RE = /^[a-z0-9._]{3,30}$/;
const RENAME_EVERY_MS = 30 * 24 * 60 * 60 * 1000;
// The switches PATCH /me accepts (api.md): the phone's set and the web's.
const NOTIFICATION_KEYS = new Set([
  "quotes",
  "order_status",
  "social",
  "payouts",
  "new_requests",
  "new_followers",
  "fresh_outfits",
  "freshness_reminders",
  "email_digest",
  "likes",
  "comments",
  "messages",
  "live_started",
  "event_reminders",
  "ads_and_offers",
]);
const PRIVACY_KEYS = new Set([
  "nearby_recommendations",
  "model_training",
  "share_links",
  "appear_on_guest_lists",
]);

/**
 * QC failure taxonomy (capture-qc.md §1–2) with the canonical retake copy
 * (flows/vault.md), ordered EXACTLY as the contract tables run — §1
 * pre-checks first, then the §2 pose rows — because multiple failures
 * report the first by table order. QC is per pose (M-10): the front pose
 * keeps the frontality row; the side pose swaps in `not_side_profile` and
 * the arms-relaxed copy. The upload path reproduces a code when a pose's
 * file name contains it (designated fixture images).
 */
const QC_PRECHECKS: [code: string, guidance: string][] = [
  ["undecodable_image", "That image couldn't be read — try another photo"],
  // The upload gate's safety check runs on the decoded photo before QC.
  [
    "refused_unsafe",
    "This photo can't be used for measuring. It may show nudity, violence or hateful symbols. Retake it in fitted clothes.",
  ],
  ["low_resolution", "Move closer or use a higher-quality camera"],
  ["poor_lighting", "Find better lighting — avoid strong backlight"],
  ["blurry", "Hold steady and retake"],
];

/**
 * Recalibrated-scan mock output (A-10b [Decided 2026-07-30]): a scan maps
 * the customer's FULL tailor template — women (18) / men (14), flows/
 * vault.md §2 — ahead of the backend pipeline recalibration. Values are
 * deterministic canonical cm at the 168 cm reference height (the store
 * scales by input height); exactly one row per template scores <0.7 so
 * the low-confidence UI stays exercised from any scan.
 */
export const SCAN_RESULTS_CM: Record<
  MeasurementTemplate,
  readonly [name: string, valueCm: number, confidence: number][]
> = {
  women: [
    ["shoulder", 42.7, 0.93],
    ["bust", 96.8, 0.9],
    ["under_bust", 86.2, 0.88],
    ["bust_span", 17.6, 0.84],
    ["waist", 78.1, 0.68],
    ["hip", 100.4, 0.9],
    ["shoulder_to_bust_point", 26.1, 0.86],
    ["shoulder_to_under_bust", 34.6, 0.85],
    ["shoulder_to_waist", 41.2, 0.9],
    ["half_length", 46.2, 0.83],
    ["waist_to_knee", 53.2, 0.87],
    ["gown_length", 123.9, 0.9],
    ["skirt_length", 71.8, 0.82],
    ["trouser_length", 99.8, 0.88],
    ["thigh", 66.3, 0.8],
    ["knee", 40.7, 0.81],
    ["sleeve_length", 37.7, 0.89],
    ["sleeve_width", 34.2, 0.86],
  ],
  men: [
    ["shoulder", 47.0, 0.93],
    ["chest", 101.5, 0.9],
    ["waist", 86.5, 0.68],
    ["top_length", 73.5, 0.88],
    ["thigh", 58.5, 0.8],
    ["hip", 100.0, 0.9],
    ["knee", 39.0, 0.81],
    ["shin", 38.0, 0.79],
    ["waist_to_knee", 57.0, 0.87],
    ["trouser_length", 104.0, 0.88],
    ["trouser_inseam", 78.5, 0.86],
    ["biceps", 33.5, 0.84],
    ["sleeve_length", 62.0, 0.89],
    ["neck", 39.5, 0.9],
  ],
};

export const QC_ORDER_FRONT: [code: string, guidance: string][] = [
  ...QC_PRECHECKS,
  ["no_body", "Make sure your whole body is visible"],
  ["multiple_bodies", "Make sure you're alone in frame"],
  ["partial_body", "Include head to ankles"],
  ["not_frontal", "Face the camera straight on"],
  ["camera_tilt", "Hold the phone upright"],
  ["arms_position", "Keep arms slightly away from your body"],
  ["too_far", "Move closer — fill more of the frame"],
  // The estimator's own refusal comes after every pose row.
  [
    "not_measurable",
    "We couldn't read your measurements. Retake both photos in fitted clothes, with trousers or leggings instead of a skirt or gown, on a floor that doesn't shine, with your whole feet showing. Wear hair and headwear flat, keep your arms slightly away and use a plain background.",
  ],
];

export const QC_ORDER_SIDE: [code: string, guidance: string][] = [
  ...QC_PRECHECKS,
  ["no_body", "Make sure your whole body is visible"],
  ["multiple_bodies", "Make sure you're alone in frame"],
  ["partial_body", "Include head to ankles"],
  // Profile orientation sits at the frontality row's position (§2 pose 2).
  ["not_side_profile", "Turn your right side to the camera"],
  ["camera_tilt", "Hold the phone upright"],
  // Arms-relaxed replaces the front pose's arms-clearance rule, same slot.
  ["arms_position", "Let your arms hang relaxed at your sides"],
  ["too_far", "Move closer — fill more of the frame"],
  // The estimator's own refusal comes after every pose row.
  [
    "not_measurable",
    "We couldn't read your measurements. Retake both photos in fitted clothes, with trousers or leggings instead of a skirt or gown, on a floor that doesn't shine, with your whole feet showing. Wear hair and headwear flat, keep your arms slightly away and use a plain background.",
  ],
];

/** The notice each parent approval state comes with, worded as the API's. */
const PARENT_NOTICE_OF: Partial<
  Record<ParentConsentFixture, { kind: NotificationKind; text: string }>
> = {
  approved: {
    kind: "parent_consent_approved",
    text: "Your parent or guardian approved your account. You can now post, message, measure and order.",
  },
  declined: {
    kind: "parent_consent_declined",
    text: "Your parent or guardian declined your account. You can ask them again from Parent Approval.",
  },
  expired: {
    kind: "parent_consent_expired",
    text: "The link we emailed your parent or guardian expired. Send a new one from Parent Approval.",
  },
};

/**
 * Notification kind → the pref that gates it (pages.md B7 Notifications). The
 * parent approval notices and report decisions (report_update) are about the
 * account itself and always go, as in the API.
 */
const KIND_TO_PREF: Partial<Record<NotificationKind, keyof NotificationPrefs>> =
  {
    quote: "quotes",
    status_change: "order_status",
    like: "likes",
    follow: "new_followers",
    comment: "comments",
    payout: "payouts",
  };

const REPORT_NOUNS: Record<string, string> = {
  post: "post",
  comment: "comment",
  reel: "Reel",
  story: "story",
  account: "profile",
  message: "message",
  live: "live stream",
  event: "event",
  conversation: "conversation",
  ad: "ad",
  review: "review",
};

/**
 * Which subjects each staff action applies to, as the API's staffActions;
 * live_comment is a live report whose id is live_comment:{id}.
 */
const STAFF_ACTIONS: Record<string, readonly string[]> = {
  hide_post: ["post", "reel", "comment", "live_comment"],
  hide_story: ["story"],
  hide_event: ["event"],
  hide_review: ["review"],
  cut_live: ["live"],
  pause_ad: ["ad"],
  remove_message: ["message", "conversation"],
  remove_member: ["conversation"],
  restrict_messaging: [
    "message",
    "conversation",
    "account",
    "comment",
    "story",
    "post",
    "reel",
    "live",
    "live_comment",
  ],
  suspend_account: [
    "post",
    "reel",
    "comment",
    "account",
    "story",
    "live",
    "live_comment",
    "event",
    "message",
    "conversation",
    "ad",
  ],
  dismiss: [
    "post",
    "reel",
    "comment",
    "account",
    "story",
    "live",
    "live_comment",
    "event",
    "message",
    "conversation",
    "ad",
  ],
};

const effectiveKind = (kind: string, subjectId: string) =>
  kind === "live" && subjectId.startsWith("live_comment:")
    ? "live_comment"
    : kind;

/** What a reporter is told once staff decide, worded as the API words it. */
export function reportDecisionText(
  kind: string,
  action: string,
  subjectId = "",
): string {
  const noun = subjectId.startsWith("live_comment:")
    ? "comment"
    : (REPORT_NOUNS[kind] ?? "content");
  return action === "dismiss"
    ? `The ${noun} you reported broke no rules`
    : `We acted on the ${noun} you reported`;
}

let nextId = 1;
function id(prefix: string): string {
  // crypto.randomUUID over Math.random — mock-only ids, but CodeQL
  // (js/insecure-randomness) is right that randomness feeding identifiers
  // should be cryptographic by default.
  return `${prefix}-${nextId++}-${uuid().slice(0, 8)}`;
}

/** A shipped order confirms itself after 14 days (order-lifecycle.md §1). */
const AUTO_RELEASE_MS = 14 * 24 * 60 * 60 * 1000;

interface MockReview extends Omit<Review, "mine" | "can_reply"> {
  designer_username: string;
  hidden: boolean;
}

function ratingOf(list: { rating: number }[]): RatingSummary {
  const stars: RatingSummary["stars"] = [0, 0, 0, 0, 0];
  for (const r of list) stars[r.rating - 1]! += 1;
  const sum = list.reduce((n, r) => n + r.rating, 0);
  return {
    average: list.length ? Math.round((sum / list.length) * 10) / 10 : 0,
    count: list.length,
    stars,
  };
}

function seedOrderReviews(): MockReview[] {
  const at = (days: number) =>
    new Date(Date.now() - days * 86_400_000).toISOString();
  const base = {
    order_id: null,
    photos: [],
    post_id: null,
    designer_username: "maisonbisi",
    hidden: false,
  };
  return [
    {
      ...base,
      id: "rev-seed-1",
      rating: 5,
      body: "The fit was perfect and it arrived two days early. The stitching on the collar is beautiful.",
      reviewer: { username: "amara.designs", avatar_url: null },
      reply: {
        body: "Thank you, it was a joy to make.",
        created_at: at(11),
      },
      created_at: at(12),
    },
    {
      ...base,
      id: "rev-seed-2",
      rating: 4,
      body: "Lovely fabric and colour. The sleeves needed a small adjustment but the designer fixed it quickly.",
      reviewer: { username: "tunde.o", avatar_url: null },
      reply: null,
      created_at: at(30),
    },
  ];
}

/** The WebP widths api/uploads writes beside an upload's master. */
const LADDER_WIDTHS = [320, 640, 1080] as const;

/**
 * An uploaded picture's ladder, as api/common answers it once the copies are
 * recorded: the rungs narrower than the master, heights rounded to its ratio.
 * The mock keeps no copies, so each rung serves the master.
 */
function mockLadder(url: string, width: number, height: number) {
  return LADDER_WIDTHS.filter((w) => w < width).map((w) => ({
    width: w,
    height: Math.round((height * w) / width),
    url: `${url}?w=${w}`,
  }));
}

function deepClone<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T;
}

/**
 * A real (minimal) PDF for the F2-9 pdf export: Helvetica text lines,
 * uncompressed streams, byte-accurate xref — enough that any viewer opens
 * it. Lines flow across as many pages as they need (PR #103 review:
 * sessions carry unbounded manual measurements + append-only corrections,
 * so a single page dropped rows below the media box). Stands in for the
 * backend's rendered report the way the rest of the mock stands in for
 * api/common.
 */
function minimalPdf(lines: string[]): Buffer {
  const escape = (s: string) =>
    s.replace(/\\/g, "\\\\").replace(/\(/g, "\\(").replace(/\)/g, "\\)");
  // 12pt Helvetica on 18pt leading from y=720 down to a 72pt bottom
  // margin → 36 lines per US-Letter page.
  const LINES_PER_PAGE = 36;
  const chunks: string[][] = [];
  for (let i = 0; i < Math.max(lines.length, 1); i += LINES_PER_PAGE) {
    chunks.push(lines.slice(i, i + LINES_PER_PAGE));
  }
  // Object layout: 1 catalog · 2 pages · 3 font · then per page i:
  // page object (4+2i) + its contents stream (5+2i).
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    `<< /Type /Pages /Kids [${chunks
      .map((_, i) => `${4 + 2 * i} 0 R`)
      .join(" ")}] /Count ${chunks.length} >>`,
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
  ];
  for (const [i, chunk] of chunks.entries()) {
    const text = chunk
      .map((line, j) => `1 0 0 1 72 ${720 - j * 18} Tm (${escape(line)}) Tj`)
      .join("\n");
    const stream = `BT\n/F1 12 Tf\n${text}\nET`;
    objects.push(
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + 2 * i} 0 R >>`,
      `<< /Length ${Buffer.byteLength(stream, "utf8")} >>\nstream\n${stream}\nendstream`,
    );
  }
  let body = "%PDF-1.4\n";
  const offsets: number[] = [];
  objects.forEach((obj, i) => {
    offsets.push(Buffer.byteLength(body, "utf8"));
    body += `${i + 1} 0 obj\n${obj}\nendobj\n`;
  });
  const xrefAt = Buffer.byteLength(body, "utf8");
  body += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const offset of offsets) {
    body += `${String(offset).padStart(10, "0")} 00000 n \n`;
  }
  body += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefAt}\n%%EOF`;
  return Buffer.from(body, "utf8");
}

/**
 * Seeded NG banks (mirrors the B8 onboarding Select). Payout surfaces
 * render the DISPLAY name ("GTBank ••• 4521 · Verified", Figma 210:3) —
 * the CBN code is a Paystack wire detail that must never reach bank_name.
 */
const BANK_NAMES: Record<string, string> = {
  "058": "GTBank",
  "044": "Access Bank",
  "057": "Zenith Bank",
  "011": "First Bank",
  "033": "UBA",
};

/** Who a block names: an account here, or a person another store seeds. */
export interface BlockRef {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

function isAccount(ref: BlockRef | Account): ref is Account {
  return "designer" in ref;
}

const BLOCK_SOURCE_KINDS = new Set([
  "post",
  "comment",
  "account",
  "story",
  "reel",
  "live",
  "event",
  "message",
  "conversation",
  "ad",
]);

/**
 * The staff row's "from which content", as the API names it: only a source
 * that is the blocked account's own reads by name. [owns] answers for the
 * content this store keeps (looks, comments, stories, the profile) and is
 * undefined for content another mock store keeps (Reels and their comments,
 * live, events, chats), which is named as given.
 */
function blockDetail(
  from: { from_kind?: string; from_id?: string } | null | undefined,
  owns: (kind: string, id: string) => boolean | undefined,
): string {
  const kind = from?.from_kind?.trim() ?? "";
  const subject = from?.from_id?.trim() ?? "";
  if (!BLOCK_SOURCE_KINDS.has(kind) || !subject || subject.length > 200) {
    return "Blocked";
  }
  if (owns(kind, subject) === false) return "Blocked";
  if (kind === "account") return "Blocked from the profile";
  if (kind === "live" && subject.startsWith("live_comment:")) {
    return `Blocked from live comment ${subject.slice("live_comment:".length)}`;
  }
  return `Blocked from ${kind} ${subject}`;
}
// The bank list as the payments provider names it, in the order the Select shows.
const PAYOUT_BANKS = [
  { code: "058", name: "Guaranty Trust Bank" },
  { code: "044", name: "Access Bank" },
  { code: "057", name: "Zenith Bank" },
  { code: "011", name: "First Bank" },
  { code: "033", name: "United Bank for Africa" },
];

/** POST /me/sessions refuses an account without both documents (api vault.go requireConsent). */
function requireConsent(account: Account): void {
  const documents = new Set(account.consent.map((c) => c.document));
  if (!documents.has("tos") || !documents.has("privacy")) {
    throw new MockApiError(
      "consent_required",
      "Accept the terms and privacy policy first",
      403,
    );
  }
}

/** A session as model.Session answers it: the weight it was taken with, always on the wire. */
function sessionOut(
  s: MeasurementSession,
  list: MeasurementTemplate | null,
): MeasurementSession {
  return deepClone({
    input_weight_kg: null,
    weight_missing: false,
    ...readMeasurements(s, list),
  });
}

export class MockStore {
  accounts: Account[] = deepClone(seedAccounts);
  designers: DesignerProfile[] = deepClone(seedDesigners);
  posts: Post[] = deepClone(seedPosts);
  comments: Comment[] = deepClone(seedComments);
  sessions: MeasurementSession[] = deepClone(seedSessions);
  orders: CommissionRequest[] = deepClone(seedOrders).map(withOrderContract);
  messages: ThreadMessage[] = deepClone(seedThreadMessages);
  notifications: Notification[] = deepClone(seedNotifications);
  /** The tailor client book and its measurement shares (R21, R5). */
  clientBook = new ClientBook(this);
  money = new MoneyOutcomes(this);
  /** Cloud instance requests and their staff queue (APP-002). */
  cloudRequests = new CloudRequests(this);
  /** Report id → every account whose report joined that open row. */
  private reporters = new Map<string, Set<string>>();
  reports: Report[] = deepClone(seedReports);
  /** Reviews of delivered orders (R48); a hidden one is off every list. */
  orderReviews: MockReview[] = seedOrderReviews();
  reviews = deepClone(seedReviews);
  /** viewer engagement: `${accountId}:${postId}` */
  likes = new Set<string>(seedLikes.map(([acc, post]) => `${acc}:${post}`));
  saves = new Set<string>(seedSaves.map(([acc, post]) => `${acc}:${post}`));
  /** `${followerAccountId}:${designerUsername}` */
  follows = new Set<string>(seedFollows.map(([a, d]) => `${a}:${d}`));
  /** When each account last changed its username (once in 30 days). */
  usernameChangedAt = new Map<string, number>();
  blocks = new Set<string>();
  /** When each block was made, by the same key, for GET /blocks. */
  private blockedAt = new Map<string, string>();
  /**
   * People the Reels and live stores seed but this store has no account for
   * (designers, hosts, commenters), by username, so they can be blocked.
   */
  private blockRefs = new Map<string, BlockRef>();
  /** Stories (D67): rows, per-viewer seen keys `${accountId}:${storyId}`, views. */
  stories: StoryRow[] = seedStories();
  storySeen = new Set<string>();
  storyViews: ViewRow[] = seedViews();
  /** Messages: conversations, messages, typing (api.md §2.8). */
  chat: ChatState = seedChat();
  /** A followed designer is live now (the LIVE ring on the tray). */
  liveNow = true;
  /** Reposts `${accountId}:${postId}` (C43). */
  reposts = new Set<string>();
  /** `${accountId}:${commentId}` comment likes */
  commentLikes = new Set<string>();
  /** Idempotency replay cache: key → serialized response (api.md §4). */
  idempotency = new Map<string, { payloadHash: string; response: unknown }>();
  /** Current pending checkout reference by order; mock checkout usually settles immediately. */
  pendingCheckoutReferences = new Map<string, string>();
  /**
   * Ranked-cursor snapshots (api.md §5 [Decided]): rank is computed at
   * first page and frozen for the cursor's 24h lifetime. Each snapshot is
   * bound to its viewer + endpoint/filter fingerprint — a cursor minted
   * on /feed is not honored on /explore or by another actor (PR #103
   * review).
   */
  rankedSnapshots = new Map<
    string,
    { ids: string[]; fingerprint: string; created_at: number }
  >();
  orderCounter = 1059;
  /** Uploaded media (composer) — stands in for object storage. */
  media = new Map<
    string,
    { data: string; contentType: string; kind?: string; owner?: string }
  >();
  /** Threads that already received the scripted counterparty reply (MI-17). */
  autoReplied = new Set<string>();

  // -- helpers --------------------------------------------------------------

  accountByUsername(username: string): Account {
    const account = this.accounts.find((a) => a.username === username);
    if (!account) {
      throw new MockApiError("not_found", "Account not found", 404);
    }
    return account;
  }

  designerByUsername(username: string): DesignerProfile | undefined {
    return this.designers.find((d) => d.username === username);
  }

  private viewPost(post: Post, viewerId: string): Post {
    const modelTags = modelTagsFor(post.id);
    return {
      // The fields the API's Post always sends (api/common/internal/model.Post, no omitempty).
      garment_length_cm: null,
      garment_length_wanted: false,
      front_photo_wanted: false,
      model_tags: [],
      ...deepClone(post),
      ...(modelTags.length > 0 ? { model_tags: deepClone(modelTags) } : {}),
      liked: this.likes.has(`${viewerId}:${post.id}`),
      saved: this.saves.has(`${viewerId}:${post.id}`),
      save_count:
        (post.save_count ?? 0) +
        [...this.saves].filter((k) => k.endsWith(`:${post.id}`)).length,
      reposted: this.reposts.has(`${viewerId}:${post.id}`),
      repost_count:
        (post.repost_count ?? 0) +
        [...this.reposts].filter((k) => k.endsWith(`:${post.id}`)).length,
    };
  }

  private notify(input: Omit<Notification, "id" | "created_at" | "read_at">) {
    // Per-event toggles (pages.md B7): a disabled pref drops the event for
    // that recipient — account_id may be an account or designer-profile id.
    const designer = this.designers.find((d) => d.id === input.account_id);
    const account = this.accounts.find(
      (a) => a.id === (designer?.account_id ?? input.account_id),
    );
    const pref = KIND_TO_PREF[input.kind];
    if (account && pref && !account.notification_prefs[pref]) {
      return;
    }
    this.notifications.unshift({
      ...input,
      id: id("ntf"),
      read_at: null,
      created_at: new Date().toISOString(),
    });
  }

  /** Same key + same payload → replay; different payload → 409 (api.md §4). */
  idempotent<T>(key: string | null, payloadHash: string, run: () => T): T {
    if (!key) return run();
    const existing = this.idempotency.get(key);
    if (existing) {
      if (existing.payloadHash !== payloadHash) {
        throw new MockApiError(
          "idempotency_conflict",
          "Idempotency key reused with a different payload",
          409,
        );
      }
      return existing.response as T;
    }
    const response = run();
    this.idempotency.set(key, { payloadHash, response });
    return response;
  }

  // -- auth & profile -------------------------------------------------------

  /** A designer's name and bio are the designer profile's, as the API reads them. */
  me(username: string): Account {
    const account = this.accountByUsername(username);
    const designer = this.designerByUsername(username);
    return deepClone({
      // What the API's Account always sends (model.Account, no omitempty);
      // a seed that leaves one out reads as an adult who finished onboarding.
      sign_in_method: "google",
      messaging_restricted_until: null,
      parent_consent: null,
      language: null,
      measurement_unit: null,
      ...account,
      age_band: account.age_band === undefined ? "18_plus" : account.age_band,
      body_chosen: account.body_chosen ?? true,
      body_step_done: account.body_step_done ?? true,
      designer: { paused_at: null, ...account.designer },
      notification_prefs: {
        social: true,
        new_requests: true,
        fresh_outfits: true,
        freshness_reminders: true,
        email_digest: false,
        ...account.notification_prefs,
      },
      consent: account.consent.map((c) => ({ granted: true, ...c })),
      display_name: designer?.display_name ?? account.display_name,
      bio: designer ? (designer.bio ?? account.bio) : account.bio,
      body_choice: bodyChoiceOf(account),
    });
  }

  /** PATCH /me/language: the interface language the account's server text is written in. */
  setLanguage(username: string, language: unknown): Account {
    if (typeof language !== "string" || !isLocale(language)) {
      throw new MockApiError(
        "validation_failed",
        "language must be en, fr, pt, sw or ar",
        422,
      );
    }
    this.accountByUsername(username).language = language;
    return this.me(username);
  }

  updateMe(
    username: string,
    patch: Partial<
      Pick<
        Account,
        | "username"
        | "display_name"
        | "bio"
        | "profile_location"
        | "measurement_template"
        | "body_choice"
        | "measurement_unit"
      >
    > & {
      /** An uploaded square picture's media id, or null for the default silhouette. */
      avatar_media_id?: string | null;
      /** Partial per-event toggles — merged over the existing prefs. */
      notification_prefs?: Partial<NotificationPrefs>;
      privacy_prefs?: Partial<PrivacyPrefs>;
      /** The body step was skipped: it ends, and no body is chosen. */
      body_step_skipped?: true;
    },
  ): Account {
    const account = this.accountByUsername(username);
    // Every check runs before the first write, as the API's one transaction
    // refuses the whole save: a rejected PATCH leaves the account untouched.
    const renaming =
      patch.username !== undefined && patch.username !== account.username
        ? patch.username
        : null;
    if (renaming !== null) {
      if (!USERNAME_RE.test(renaming)) {
        throw new MockApiError(
          "validation_failed",
          "Username must be 3-30 chars of a-z 0-9 . _",
          422,
        );
      }
      const changed = this.usernameChangedAt.get(account.id);
      if (changed !== undefined && Date.now() - changed < RENAME_EVERY_MS) {
        throw new MockApiError(
          "rename_too_soon",
          "You can change your username once every 30 days",
          409,
        );
      }
      if (
        isReservedUsername(renaming) ||
        this.accounts.some(
          (a) => a.username.toLowerCase() === renaming.toLowerCase(),
        )
      ) {
        throw new MockApiError("name_taken", "That username is taken", 409);
      }
    }
    // The API trims and counts characters, not UTF-16 units.
    const name = patch.display_name?.trim();
    if (name !== undefined && (name === "" || [...name].length > 60)) {
      throw new MockApiError(
        "validation_failed",
        "display_name must be 1-60 characters",
        422,
      );
    }
    const bio = patch.bio?.trim();
    if (bio !== undefined && [...bio].length > 300) {
      throw new MockApiError(
        "validation_failed",
        "bio is at most 300 characters",
        422,
      );
    }
    // The API refuses a switch it does not know (422), as here.
    const unknown = [
      ...Object.keys(patch.notification_prefs ?? {}).filter(
        (k) => !NOTIFICATION_KEYS.has(k),
      ),
      ...Object.keys(patch.privacy_prefs ?? {}).filter(
        (k) => !PRIVACY_KEYS.has(k),
      ),
    ];
    if (unknown.length > 0) {
      throw new MockApiError(
        "validation_failed",
        `unknown preference ${unknown[0]}`,
        422,
      );
    }
    // A-10: the manual-entry field set (flows/vault.md §2) — settable and
    // editable, never clearable back to null.
    if (
      patch.measurement_template !== undefined &&
      (patch.measurement_template === null ||
        !["women", "men"].includes(patch.measurement_template))
    ) {
      throw new MockApiError(
        "validation_failed",
        "measurement_template must be women or men",
        422,
      );
    }

    if (
      patch.body_choice !== undefined &&
      !["women", "men", "neutral"].includes(patch.body_choice)
    ) {
      throw new MockApiError(
        "validation_failed",
        "body_choice must be women, men or neutral",
        422,
      );
    }

    // The profile photo: an avatar-kind upload of the caller's own that no one
    // else wears, or null for the default silhouette.
    let avatarUrl: string | null | undefined;
    if (patch.avatar_media_id !== undefined) {
      const mediaId = patch.avatar_media_id;
      if (mediaId === null) {
        avatarUrl = null;
      } else {
        const media =
          typeof mediaId === "string" ? this.media.get(mediaId) : undefined;
        if (!media || (media.owner && media.owner !== username)) {
          throw new MockApiError(
            "validation_failed",
            "avatar_media_id is not one of your uploads",
            422,
          );
        }
        if (media.kind !== "avatar") {
          throw new MockApiError(
            "validation_failed",
            "That upload is not a profile photo",
            422,
          );
        }
        avatarUrl = `/api/mock/v1/media/${mediaId}`;
        if (
          this.accounts.some(
            (a) => a.id !== account.id && a.avatar_url === avatarUrl,
          )
        ) {
          throw new MockApiError(
            "validation_failed",
            "That photo is already in use",
            422,
          );
        }
      }
    }

    if (renaming !== null) {
      this.rename(account.username, renaming);
      this.usernameChangedAt.set(account.id, Date.now());
    }
    const designer = this.designerByUsername(account.username);
    if (name !== undefined) {
      account.display_name = name;
      if (designer) {
        designer.display_name = name;
        for (const post of this.posts) {
          if (post.designer.id === designer.id)
            post.designer.display_name = name;
        }
      }
    }
    if (bio !== undefined) {
      account.bio = bio;
      if (designer) designer.bio = bio;
    }
    if (avatarUrl !== undefined) {
      account.avatar_url = avatarUrl;
      if (designer) {
        designer.avatar_url = avatarUrl;
        for (const post of this.posts) {
          if (post.designer.id === designer.id)
            post.designer.avatar_url = avatarUrl;
        }
      }
    }
    if (patch.profile_location !== undefined) {
      account.profile_location = patch.profile_location;
      // The designer profile's cached location mirrors the account's —
      // settings B7 is the single write path (X-10 tier 1), and near-me
      // must rank against the CURRENT value (PR #103 review).
      if (designer) designer.location = patch.profile_location;
    }
    if (patch.notification_prefs !== undefined) {
      account.notification_prefs = {
        ...account.notification_prefs,
        ...patch.notification_prefs,
      };
    }
    if (
      patch.privacy_prefs?.model_training !== undefined &&
      patch.privacy_prefs.model_training !==
        account.privacy_prefs.model_training
    ) {
      // Only 18 and over can grant it (api accounts.go: minor_not_eligible).
      if (patch.privacy_prefs.model_training && account.age_band === "13_17") {
        throw new MockApiError(
          "forbidden",
          "Model training is for accounts aged 18 and over",
          403,
          { reason: "minor_not_eligible" },
        );
      }
      // A change is a new consent record; the latest decision wins (api accounts.go).
      account.consent = [
        ...account.consent,
        {
          document: "model_training",
          version: "1",
          granted: patch.privacy_prefs.model_training,
          accepted_at: new Date().toISOString(),
        },
      ];
    }
    if (patch.privacy_prefs !== undefined) {
      account.privacy_prefs = {
        ...account.privacy_prefs,
        ...patch.privacy_prefs,
      };
    }
    if (patch.measurement_template !== undefined) {
      account.measurement_template = patch.measurement_template;
    }
    if (patch.measurement_unit !== undefined) {
      account.measurement_unit = patch.measurement_unit;
    }
    if (patch.body_step_skipped === true) {
      account.body_step_done = true;
    }
    if (patch.body_choice !== undefined) {
      account.body_choice = patch.body_choice;
      account.body_chosen = true;
      account.body_step_done = true;
      // The measurement set starts from the body chosen; one already set stays.
      if (patch.body_choice !== "neutral" && !account.measurement_template) {
        account.measurement_template = patch.body_choice;
      }
    }
    return deepClone(account);
  }

  /**
   * The API joins every row to the account by id, so a rename moves the
   * designer profile, the posts and the follows with it, and the old name
   * finds nothing; the caller's session keeps working (mocks/renames.ts).
   */
  private rename(from: string, to: string) {
    const account = this.accountByUsername(from);
    const designer = this.designerByUsername(from);
    account.username = to;
    if (designer) designer.username = to;
    for (const post of this.posts) {
      if (post.designer.username === from) post.designer.username = to;
    }
    const suffix = `:${from}`;
    this.follows = new Set(
      [...this.follows].map((k) =>
        k.endsWith(suffix) ? `${k.slice(0, -suffix.length)}:${to}` : k,
      ),
    );
    recordRename(from, to);
  }

  /** GDPR-parity data export (pages.md B7 Account & data; data-model §4). */
  exportData(username: string): Record<string, unknown> {
    const account = this.accountByUsername(username);
    return deepClone({
      account,
      sessions: this.sessions.filter((s) => s.customer_id === account.id),
      orders: this.orders.filter((o) => o.customer.id === account.id),
      consent: account.consent,
      saved_post_ids: [...this.saves]
        .filter((k) => k.startsWith(`${account.id}:`))
        .map((k) => k.split(":")[1]),
      exported_at: new Date().toISOString(),
    });
  }

  /** Delete-all request — flags the account; purge is a backend job later. */
  requestDeletion(username: string): Account {
    const account = this.accountByUsername(username);
    account.deletion_state = "deletion_pending";
    return deepClone(account);
  }

  // -- age band and parent consent (api.md parent consent) ------------------

  setAgeBand(
    username: string,
    input: {
      band?: string;
      parent_consent?: boolean;
      parent_email?: string;
      parent_name?: string;
    },
  ): Account {
    const account = this.accountByUsername(username);
    // Under 13 is refused and nothing is stored (R31).
    if (input.band === "under_13") {
      throw new MockApiError(
        "under_13",
        "Apparule is for people 13 and over",
        422,
      );
    }
    if (input.band !== "13_17" && input.band !== "18_plus") {
      throw new MockApiError(
        "validation_failed",
        "band must be 13_17, 18_plus or under_13",
        422,
      );
    }
    if (account.age_band === "13_17" && input.band === "18_plus") {
      throw new MockApiError(
        "age_band_locked",
        "This band can't be raised from the account; contact support",
        409,
      );
    }
    if (input.band === "18_plus") {
      account.age_band = "18_plus";
      account.parent_consent = null;
      return deepClone(account);
    }
    if (!input.parent_consent) {
      throw new MockApiError(
        "parent_consent_required",
        "An account of 13 to 17 needs a parent's consent",
        422,
      );
    }
    const sent = this.queueParentConsent(
      account,
      input.parent_email ?? "",
      input.parent_name ?? "",
    );
    account.age_band = "13_17";
    if (account.parent_consent?.state !== "approved")
      account.parent_consent = sent;
    return deepClone(account);
  }

  /**
   * TEST_MODE: put a 13 to 17 account in one parent approval state, shaped
   * as GET /me sends it (parent-consent-fixtures), for pictures and journeys.
   */
  setParentConsentAs(
    username: string,
    kind: ParentConsentFixture,
    opts: { email?: string; name?: string; sentAt?: string } = {},
  ): Account {
    const account = this.accountByUsername(username);
    account.age_band = "13_17";
    account.parent_consent = parentConsentAs(kind, opts);
    // The notice the API writes with the answer or the expiry
    // (glue_agebands.go DecideParentConsent and the sweep).
    const notice = PARENT_NOTICE_OF[kind];
    if (notice) {
      this.notify({
        account_id: account.id,
        kind: notice.kind,
        payload_ref: account.username,
        text: notice.text,
        actor: null,
        thumb_url: null,
      });
    }
    return deepClone(account);
  }

  sendParentConsent(
    username: string,
    parentEmail: string,
    parentName: string,
  ): Account {
    const account = this.accountByUsername(username);
    if (
      account.age_band !== "13_17" ||
      account.parent_consent?.state === "approved"
    ) {
      throw new MockApiError(
        "parent_consent_not_needed",
        "Only an account of 13 to 17 needs a parent's approval",
        409,
      );
    }
    const declinedBy = account.parent_consent?.declined_by ?? null;
    if (declinedBy && parentEmail.trim().toLowerCase() !== declinedBy) {
      throw new MockApiError(
        "parent_consent_declined",
        "Your parent or guardian declined. Only they can be asked again; to ask someone else, contact support",
        409,
        { declined_by: declinedBy },
      );
    }
    account.parent_consent = {
      ...this.queueParentConsent(account, parentEmail, parentName),
      declined_by: declinedBy,
    };
    return deepClone(account);
  }

  private queueParentConsent(account: Account, raw: string, rawName: string) {
    const email = raw.trim().toLowerCase();
    if (!email) {
      throw new MockApiError(
        "parent_email_required",
        "Enter your parent or guardian's email",
        422,
      );
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new MockApiError(
        "validation_failed",
        "A valid parent or guardian email is required",
        422,
      );
    }
    if (email === account.email.toLowerCase()) {
      throw new MockApiError(
        "parent_email_own",
        "Use your parent or guardian's email, not your own",
        422,
      );
    }
    const name = rawName.trim();
    const length = [...name].length;
    if (length < 2 || length > 80) {
      throw new MockApiError(
        "validation_failed",
        "Enter your parent or guardian's name, 2 to 80 characters",
        422,
      );
    }
    if (/[^\p{L}\p{M} '’.-]/u.test(name)) {
      throw new MockApiError(
        "validation_failed",
        "Use letters, spaces, apostrophes and hyphens in your parent or guardian's name",
        422,
      );
    }
    const now = Date.now();
    return {
      state: "pending" as const,
      parent_email: email,
      parent_name: name,
      sent_at: new Date(now).toISOString(),
      expires_at: new Date(now + 7 * 86_400_000).toISOString(),
      expired: false,
    };
  }

  /** The parent's page in TEST_MODE: one link per state, `demo-pending` answerable. */
  consentLinks: Record<string, ParentConsentLink> = (() => {
    const child = { display_name: "Tobi Adeyemi", username: "tobi.makes" };
    const expires = new Date(Date.now() + 6 * 86_400_000).toISOString();
    const allows = [
      "See looks, designers and events",
      "Post looks, stories and comments",
      "Message other people",
      "Measure their body with the phone camera",
      "Order clothes from designers",
    ];
    const link = (state: ParentConsentLink["state"]): ParentConsentLink => ({
      state,
      child,
      expires_at: expires,
      decided_at:
        state === "approved" || state === "declined"
          ? new Date().toISOString()
          : null,
      allows,
      product: { name: "Apparule", maker: "Cuesoft" },
    });
    return {
      "demo-pending": link("pending"),
      "demo-approved": link("approved"),
      "demo-declined": link("declined"),
      "demo-expired": link("expired"),
      "demo-replaced": link("replaced"),
    };
  })();

  consentLink(token: string): ParentConsentLink {
    if (token === "demo-self") {
      throw new MockApiError(
        "forbidden",
        "Only your parent or guardian can open this link",
        403,
        { reason: "consent_self" },
      );
    }
    const link = this.consentLinks[token];
    if (!link) throw new MockApiError("not_found", "Not found", 404);
    return deepClone(link);
  }

  decideConsentLink(token: string, decision: string): ParentConsentLink {
    const link = this.consentLinks[token];
    if (!link) throw new MockApiError("not_found", "Not found", 404);
    if (decision === "withdraw") {
      if (link.state !== "approved") {
        throw new MockApiError(
          "consent_not_approved",
          "Only an approval given from this link can be withdrawn",
          409,
          { state: link.state },
        );
      }
      link.state = "declined";
      link.decided_at = new Date().toISOString();
      return deepClone(link);
    }
    if (decision !== "approve" && decision !== "decline") {
      throw new MockApiError(
        "validation_failed",
        "decision must be approve, decline or withdraw",
        422,
      );
    }
    if (link.state === "approved" || link.state === "declined") {
      throw new MockApiError(
        "consent_already_decided",
        "This link has already been used",
        409,
        { state: link.state },
      );
    }
    if (link.state === "expired") {
      throw new MockApiError(
        "consent_link_expired",
        "This link has expired",
        410,
      );
    }
    if (link.state === "replaced") {
      throw new MockApiError(
        "consent_link_replaced",
        "A newer link was sent; use the newest email",
        410,
      );
    }
    link.state = decision === "approve" ? "approved" : "declined";
    link.decided_at = new Date().toISOString();
    return deepClone(link);
  }

  // -- social ---------------------------------------------------------------

  /**
   * Ranked pagination (api.md §5 [Decided]): the cursor encodes a snapshot
   * of the ranked order frozen at first-page time for its 24h lifetime, so
   * pages never duplicate or skip posts within one scroll session — new
   * posts appear on refresh, not mid-scroll; posts deleted after the
   * snapshot simply drop out. Engagement state (liked/saved/counts) stays
   * live — only the RANK is frozen. Expired/garbled cursors start a fresh
   * scroll session (PR #103 review: the plain offset cursor recomputed the
   * rank per page and could duplicate or skip).
   */
  rankedPage(
    viewerUsername: string,
    queryFingerprint: string,
    rank: () => Post[],
    cursorRaw: string | null,
    limit: number,
  ): { items: Post[]; next_cursor: string | null } {
    const viewer = this.accountByUsername(viewerUsername);
    const fingerprint = `${viewer.id}|${queryFingerprint}`;
    const DAY_MS = 24 * 60 * 60 * 1000;
    // Registry hygiene = expiry only: snapshots live for the FULL 24h
    // cursor lifetime (PR #103 review: size-based FIFO eviction silently
    // invalidated still-active cursors under multi-user load, producing
    // duplicate/skipped pages).
    for (const [key, snapshot] of this.rankedSnapshots) {
      if (Date.now() - snapshot.created_at >= DAY_MS) {
        this.rankedSnapshots.delete(key);
      }
    }
    let snapshotId: string | null = null;
    let offset = 0;
    if (cursorRaw) {
      const decoded = Buffer.from(cursorRaw, "base64url").toString("utf8");
      const at = decoded.lastIndexOf(":");
      const id = decoded.slice(0, at);
      const parsedOffset = Number(decoded.slice(at + 1));
      const snapshot = this.rankedSnapshots.get(id);
      if (
        snapshot &&
        snapshot.fingerprint === fingerprint &&
        Number.isFinite(parsedOffset) &&
        parsedOffset >= 0
      ) {
        snapshotId = id;
        offset = parsedOffset;
      }
    }
    if (snapshotId === null) {
      snapshotId = id("rank");
      this.rankedSnapshots.set(snapshotId, {
        ids: rank().map((p) => p.id),
        fingerprint,
        created_at: Date.now(),
      });
    }
    const snapshot = this.rankedSnapshots.get(snapshotId)!;
    const live = new Map(this.posts.map((p) => [p.id, p] as const));
    const items: Post[] = [];
    let i = offset;
    for (; i < snapshot.ids.length && items.length < limit; i++) {
      const post = live.get(snapshot.ids[i]);
      if (post) items.push(this.viewPost(post, viewer.id));
    }
    return {
      items,
      next_cursor:
        i < snapshot.ids.length
          ? Buffer.from(`${snapshotId}:${i}`, "utf8").toString("base64url")
          : null,
    };
  }

  feed(viewerUsername: string): Post[] {
    const viewer = this.accountByUsername(viewerUsername);
    const followed = new Set(
      [...this.follows]
        .filter((f) => f.startsWith(`${viewer.id}:`))
        .map((f) => f.split(":")[1]),
    );
    return this.posts
      .filter((p) => followed.has(p.designer.username))
      .filter((p) => !this.blockedEither(viewerUsername, p.designer.username))
      .sort(
        (a, b) =>
          new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
      )
      .map((p) => this.viewPost(p, viewer.id));
  }

  /** For You (api.md §2.3): every visible look of someone else, engagement over age, followed designers ahead. */
  forYou(viewerUsername: string): Post[] {
    const viewer = this.accountByUsername(viewerUsername);
    const followed = (p: Post) =>
      this.follows.has(`${viewer.id}:${p.designer.username}`);
    const sponsoredId = sponsoredPostId(this, viewerUsername);
    const ranked = this.posts
      .filter(
        (p) =>
          p.designer.username !== viewerUsername &&
          p.id !== sponsoredId &&
          !this.blockedEither(viewerUsername, p.designer.username) &&
          this.authorDiscoverable(viewer, p),
      )
      .sort(
        (a, b) =>
          Number(followed(b)) - Number(followed(a)) ||
          b.like_count - a.like_count,
      );
    // D77: one Sponsored card after the third organic one.
    if (sponsoredId) {
      const at = Math.min(3, ranked.length);
      const sponsored = this.posts.find((p) => p.id === sponsoredId)!;
      ranked.splice(at, 0, sponsored);
    }
    return ranked.map((p) => this.viewPost(p, viewer.id));
  }

  setRepost(postId: string, viewerUsername: string, on: boolean): number {
    const viewer = this.accountByUsername(viewerUsername);
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    const key = `${viewer.id}:${postId}`;
    if (on) this.reposts.add(key);
    else this.reposts.delete(key);
    return this.viewPost(post, viewer.id).repost_count ?? 0;
  }

  /** POST /posts/{id}/share: counts the share and answers the new total. */
  sharePost(postId: string): { share_count: number } {
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    post.share_count = (post.share_count ?? 0) + 1;
    return { share_count: post.share_count };
  }

  explore(
    viewerUsername: string,
    q?: string,
    tags?: string[],
    priceBand?: "budget" | "mid" | "premium",
    maxTurnaroundDays?: number,
    nearMe?: boolean,
    category?: PostCategory,
  ): Post[] {
    const viewer = this.accountByUsername(viewerUsername);
    let posts = this.posts.filter(
      (p) =>
        !this.blockedEither(viewerUsername, p.designer.username) &&
        this.authorDiscoverable(viewer, p),
    );
    if (q) {
      const needle = q.toLowerCase();
      posts = posts.filter(
        (p) =>
          p.caption.toLowerCase().includes(needle) ||
          p.designer.username.includes(needle) ||
          p.designer.display_name.toLowerCase().includes(needle) ||
          (p.designer.city ?? "").toLowerCase().includes(needle) ||
          p.style_tags.some((t) => t.includes(needle)),
      );
    }
    if (tags && tags.length > 0) {
      posts = posts.filter((p) => tags.some((t) => p.style_tags.includes(t)));
    }
    if (category) {
      posts = posts.filter((p) => inCategory(p.style_tags, category));
    }
    if (priceBand) {
      // bands: budget <25k, mid 25–100k, premium >100k NGN (api.md §5)
      posts = posts.filter((p) => {
        if (p.base_price_cents === null) return false;
        const major = p.base_price_cents / 10 ** currencyExponent(p.currency);
        if (priceBand === "budget") return major < 25_000;
        if (priceBand === "mid") return major >= 25_000 && major <= 100_000;
        return major > 100_000;
      });
    }
    if (maxTurnaroundDays !== undefined) {
      posts = posts.filter((p) => p.turnaround_days <= maxTurnaroundDays);
    }
    posts.sort(
      (a, b) =>
        new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
    );
    if (nearMe) {
      // Proximity RANKING, not a hard gate (pages.md B2, X-10 tier 1):
      // designer profile_location vs the caller's — city > state > country;
      // locationless designers simply don't rank (sort last). Recency holds
      // within a tier. Callers without a profile location keep recency order.
      const home = viewer.profile_location;
      if (home) {
        const tierOf = (post: Post): number => {
          const loc = this.designerByUsername(post.designer.username)?.location;
          if (!loc) return 3;
          // City/state names repeat across countries (locations are
          // free-text and editable), so the finer tiers require country
          // equality first (PR #103 review).
          if (loc.country !== home.country) return 3;
          if (loc.city === home.city && loc.state === home.state) return 0;
          if (loc.state === home.state) return 1;
          return 2;
        };
        // Array.prototype.sort is stable — recency survives within tiers.
        posts.sort((a, b) => tierOf(a) - tierOf(b));
      }
    }
    return posts.map((p) => this.viewPost(p, viewer.id));
  }

  post(idOrPermalink: string, viewerUsername: string): Post {
    const post = this.posts.find((p) => p.id === idOrPermalink);
    if (!post || this.blockedEither(viewerUsername, post.designer.username)) {
      throw new MockApiError("not_found", "Post not found", 404);
    }
    const viewer = this.accountByUsername(viewerUsername);
    return this.viewPost(post, viewer.id);
  }

  createPost(
    designerUsername: string,
    input: {
      caption: string;
      style_tags: string[];
      base_price_cents: number | null;
      /**
       * The ISO 4217 code `price` names; absent for a bare base_price_cents,
       * which is in the designer's profile country's currency.
       */
      currency?: string;
      turnaround_days: number;
      garment_length_cm?: number;
      media: { url: string; alt_text: string }[];
    },
  ): Post {
    const account = this.accountByUsername(designerUsername);
    // Like the API (api.md §5): `price` names its currency, a bare
    // base_price_cents is in the profile country's, none is assumed, and a
    // post with no price carries none.
    const currency =
      input.currency === undefined
        ? (currencyOfCountry(
            MOCK_COUNTRIES,
            account.profile_location?.country,
          ) ?? "")
        : input.currency.trim().toUpperCase();
    if (input.base_price_cents !== null && !CURRENCIES[currency]) {
      throw input.currency === undefined
        ? new MockApiError(
            "price_currency_missing",
            "Give the price its currency, or add your country to your profile",
            422,
          )
        : new MockApiError(
            "validation_failed",
            "price must be a positive amount in a supported currency",
            422,
          );
    }
    const designer = this.designerByUsername(designerUsername);
    // Posting is allowed pre-KYC; accepting requests is not (flows/designer.md
    // §1 — the A-2 gate lives on createRequest as `post_unavailable`).
    if (!designer || !account.designer.enabled) {
      throw new MockApiError(
        "designer_profile_required",
        "Enable a designer profile to post",
        403,
      );
    }
    if (input.media.length === 0 || input.media.length > 10) {
      throw new MockApiError(
        "validation_failed",
        "Posts carry 1-10 images",
        422,
      );
    }
    const postId = id("post");
    const post: Post = {
      id: postId,
      designer: {
        id: designer.id,
        username: designer.username,
        display_name: designer.display_name,
        avatar_url: designer.avatar_url,
        verified: designer.verified,
      },
      caption: input.caption,
      style_tags: input.style_tags,
      base_price_cents: input.base_price_cents,
      currency: input.base_price_cents === null ? "" : currency,
      turnaround_days: input.turnaround_days,
      garment_length_cm: input.garment_length_cm ?? null,
      garment_length_wanted: false,
      front_photo_wanted: false,
      media: input.media.map((m, i) => ({
        id: `${postId}-m${i}`,
        post_id: postId,
        url: m.url,
        position: i,
        alt_text: m.alt_text || `Outfit by ${designer.display_name}`,
        width: 1024,
        height: 1280,
        // A composer upload gets its copies, as on the stack; a picture
        // named by URL (a demo one) is not an upload and offers its master.
        ...(m.url.startsWith("/api/mock/v1/media/")
          ? { variants: mockLadder(m.url, 1024, 1280) }
          : {}),
      })),
      like_count: 0,
      comment_count: 0,
      // The API's create answer carries the counts, the Try On flag and the model tags from the start.
      save_count: 0,
      share_count: 0,
      try_on_ready: false,
      model_tags: [],
      liked: false,
      saved: false,
      created_at: new Date().toISOString(),
    };
    this.posts.unshift(post);
    // posts_count derives from the post list at read time (projectDesigner) —
    // delete needs no mirror bookkeeping either.
    return deepClone(post);
  }

  /** PATCH /posts/{id}: the author's caption, price and turnaround. */
  updatePost(
    postId: string,
    actorUsername: string,
    patch: {
      caption?: string;
      price?: { amount_minor: number; currency: string };
      clear_price?: boolean;
      turnaround_days?: number;
      garment_length_cm?: number;
      clear_garment_length?: boolean;
    },
  ): Post {
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    if (post.designer.username !== actorUsername) {
      throw new MockApiError("forbidden", "Only the author can edit", 403);
    }
    if (patch.caption !== undefined) {
      const caption = patch.caption.trim();
      if (!caption || caption.length > 500) {
        throw new MockApiError(
          "validation_failed",
          "Caption must be 1-500 characters",
          422,
        );
      }
      post.caption = caption;
    }
    if (patch.turnaround_days !== undefined) {
      post.turnaround_days = patch.turnaround_days;
    }
    if (patch.clear_garment_length) {
      post.garment_length_cm = null;
    } else if (patch.garment_length_cm !== undefined) {
      if (patch.garment_length_cm < 20 || patch.garment_length_cm > 300) {
        throw new MockApiError(
          "validation_failed",
          "garment_length_cm must be 20-300",
          422,
        );
      }
      post.garment_length_cm = patch.garment_length_cm;
      post.garment_length_wanted = false;
    }
    if (patch.clear_price) {
      post.base_price_cents = null;
    } else if (patch.price) {
      post.base_price_cents = patch.price.amount_minor;
      post.currency = patch.price.currency;
    }
    return deepClone(post);
  }

  deletePost(postId: string, actorUsername: string): void {
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    if (post.designer.username !== actorUsername) {
      throw new MockApiError("forbidden", "Only the author can delete", 403);
    }
    this.posts = this.posts.filter((p) => p.id !== postId);
  }

  /** Idempotent like/save toggles (MI-18 optimistic semantics). */
  setEngagement(
    postId: string,
    viewerUsername: string,
    kind: "like" | "save",
    on: boolean,
  ): void {
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    const viewer = this.accountByUsername(viewerUsername);
    const set = kind === "like" ? this.likes : this.saves;
    const key = `${viewer.id}:${postId}`;
    const had = set.has(key);
    if (on && !had) {
      set.add(key);
      if (kind === "like") post.like_count += 1;
    } else if (!on && had) {
      set.delete(key);
      if (kind === "like") post.like_count -= 1;
    }
  }

  commentsFor(postId: string, viewerUsername?: string): Comment[] {
    if (!this.posts.some((p) => p.id === postId)) {
      throw new MockApiError("not_found", "Post not found", 404);
    }
    const viewerId = viewerUsername
      ? this.accountByUsername(viewerUsername).id
      : null;
    return deepClone(
      this.comments
        .filter((c) => c.post_id === postId && !c.hidden_by_moderation)
        .filter(
          (c) =>
            !viewerUsername ||
            !this.blockedEither(viewerUsername, c.author.username),
        )
        .sort(
          (a, b) =>
            new Date(a.created_at).getTime() - new Date(b.created_at).getTime(),
        ),
    ).map((c) => ({
      ...c,
      parent_id: c.parent_id ?? null,
      liked: viewerId !== null && this.commentLikes.has(`${viewerId}:${c.id}`),
    }));
  }

  hasComment(commentId: string): boolean {
    return this.comments.some((c) => c.id === commentId);
  }

  /** POST/DELETE /comments/{id}/like: idempotent, answers the comment. */
  setCommentLike(
    commentId: string,
    viewerUsername: string,
    on: boolean,
  ): Comment {
    const comment = this.comments.find((c) => c.id === commentId);
    if (!comment || comment.hidden_by_moderation) {
      throw new MockApiError("not_found", "Comment not found", 404);
    }
    const key = `${this.accountByUsername(viewerUsername).id}:${commentId}`;
    if (on && !this.commentLikes.has(key)) {
      this.commentLikes.add(key);
      comment.like_count += 1;
    } else if (!on && this.commentLikes.has(key)) {
      this.commentLikes.delete(key);
      comment.like_count -= 1;
    }
    return {
      ...deepClone(comment),
      parent_id: comment.parent_id ?? null,
      liked: on,
    };
  }

  /** DELETE /comments/{id}: the author or the post's designer; replies go too. */
  deleteComment(commentId: string, actorUsername: string): void {
    const comment = this.comments.find((c) => c.id === commentId);
    if (!comment) throw new MockApiError("not_found", "Comment not found", 404);
    const post = this.posts.find((p) => p.id === comment.post_id);
    if (
      comment.author.username !== actorUsername &&
      post?.designer.username !== actorUsername
    ) {
      throw new MockApiError("forbidden", "Only the author can delete", 403);
    }
    const before = this.comments.length;
    this.comments = this.comments.filter(
      (c) => c.id !== commentId && c.parent_id !== commentId,
    );
    if (post) {
      post.comment_count = Math.max(
        0,
        post.comment_count - (before - this.comments.length),
      );
    }
  }

  addComment(
    postId: string,
    authorUsername: string,
    body: string,
    parentId: string | null = null,
  ): Comment {
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    if (!body || body.length > 500) {
      throw new MockApiError(
        "validation_failed",
        "Comment body must be 1-500 characters",
        422,
      );
    }
    // A reply names a comment of the same post and is stored under its
    // top-level comment (api.md §2.3).
    let topLevel: string | null = null;
    if (parentId !== null) {
      const parent = this.comments.find(
        (c) => c.id === parentId && c.post_id === postId,
      );
      if (!parent)
        throw new MockApiError("not_found", "Comment not found", 404);
      topLevel = parent.parent_id ?? parent.id;
    }
    const author = this.accountByUsername(authorUsername);
    const comment: Comment = {
      id: id("cmt"),
      post_id: postId,
      author: {
        id: author.id,
        username: author.username,
        avatar_url: author.avatar_url,
      },
      body,
      like_count: 0,
      liked: false,
      parent_id: topLevel,
      hidden_by_moderation: false,
      created_at: new Date().toISOString(),
    };
    this.comments.push(comment);
    post.comment_count += 1;
    return deepClone(comment);
  }

  // -- profiles & social lists (pages.md B6/B2 — mock-ahead-of-contract) ----

  /** The accounts following a designer — one derivation backs the B6
   *  followers sheet AND the profile-header count. */
  private followerAccountsOf(designerUsername: string): Account[] {
    return this.accounts.filter((a) =>
      this.follows.has(`${a.id}:${designerUsername}`),
    );
  }

  /** The accounts an account follows — backs the following sheet + count. */
  private followingAccountsOf(accountId: string): Account[] {
    return [...this.follows]
      .filter((k) => k.startsWith(`${accountId}:`))
      .map((k) => this.accounts.find((a) => a.username === k.split(":")[1]))
      .filter((a): a is Account => a !== undefined);
  }

  /**
   * DESIGNER_PROFILE projection: the social counts DERIVE from the follow
   * graph and the post list at read time — stored count fields are never
   * served (pages.md B6 derived-counts rule). Deriving through the exact
   * helpers that back the followers/following sheets makes header-vs-sheet
   * disagreement structurally impossible (live bug 2026-07-22: enabling a
   * designer profile served the fresh entity's stored zeros while the
   * graph-backed sheets kept the real lists).
   */
  private projectDesigner(designer: DesignerProfile): DesignerProfile {
    return {
      ...deepClone(designer),
      followers_count: this.followerAccountsOf(designer.username).length,
      following_count: this.followingAccountsOf(designer.account_id).length,
      posts_count: this.posts.filter(
        (p) => p.designer.username === designer.username,
      ).length,
    };
  }

  /**
   * D72 discovery, as the engine applies it: an account aged 13 to 17, or
   * with no band, comes up in search, Explore, For You, reposts, events and
   * other people's follow lists only for a viewer who answered 13 to 17,
   * follows them or shares an order with them; a viewer who has not answered
   * finds adults only. A seed account that leaves the field out is an adult
   * that answered.
   */
  private discoverable(viewer: Account, target: Account): boolean {
    const adult = (a: Account) =>
      a.age_band === "18_plus" || a.age_band === undefined;
    if (
      adult(target) ||
      target.id === viewer.id ||
      viewer.age_band === "13_17"
    ) {
      return true;
    }
    if (this.follows.has(`${viewer.id}:${target.username}`)) return true;
    return this.orders.some(
      (o) =>
        (o.customer.id === viewer.id &&
          o.designer.username === target.username) ||
        (o.customer.id === target.id &&
          o.designer.username === viewer.username),
    );
  }

  /**
   * discoverable by username, for the stores beside this one (Reels, events);
   * a viewer with no account finds adults only.
   */
  discoverableBy(viewerUsername: string, username: string): boolean {
    const target = this.accounts.find((a) => a.username === username);
    if (target === undefined) return true;
    const viewer = this.accounts.find((a) => a.username === viewerUsername);
    if (viewer === undefined) {
      return target.age_band === "18_plus" || target.age_band === undefined;
    }
    return this.discoverable(viewer, target);
  }

  /** discoverable for the author of a post. */
  private authorDiscoverable(viewer: Account, post: Post): boolean {
    const author = this.accounts.find(
      (a) => a.username === post.designer.username,
    );
    return author === undefined || this.discoverable(viewer, author);
  }

  /** The account's photo, else the designer's, else the first look they published (the seed's own photography). */
  private avatarOf(account: Account): string | null {
    return (
      account.avatar_url ??
      this.designerByUsername(account.username)?.avatar_url ??
      this.posts.find((p) => p.designer.username === account.username)?.designer
        .avatar_url ??
      null
    );
  }

  private summaryOf(account: Account, viewer: Account): UserSummary {
    const designer = this.designerByUsername(account.username);
    return {
      username: account.username,
      display_name: account.display_name,
      avatar_url: this.avatarOf(account),
      verified: designer?.verified ?? false,
      is_designer: designer !== undefined,
      meta: designer ? designer.bio.split(/[.·]/)[0].trim() : null,
      city: designer?.location?.city ?? null,
      viewer_follows:
        designer !== undefined &&
        this.follows.has(`${viewer.id}:${account.username}`),
    };
  }

  profileFor(username: string, viewerUsername: string): PublicProfile {
    const viewer = this.accountByUsername(viewerUsername);
    if (this.blockedEither(viewerUsername, username)) {
      throw new MockApiError("not_found", "Account not found", 404);
    }
    const designer = this.designerByUsername(username);
    if (designer) {
      const projected = this.projectDesigner(designer);
      const self = viewer.username === username;
      return {
        kind: "designer",
        // As service.publicDesigner: someone else's profile hides the payout
        // details and keeps only the KYC state.
        designer: {
          ...projected,
          payout_account: self
            ? { bank_code: null, ...projected.payout_account }
            : {
                provider_ref: null,
                bank_code: null,
                bank_name: null,
                account_last4: null,
                kyc_state: projected.payout_account.kyc_state,
              },
        } as DesignerProfile,
        viewer_follows: this.follows.has(`${viewer.id}:${username}`),
        viewer_is_self: viewer.username === username,
      };
    }
    const account = this.accountByUsername(username);
    return {
      kind: "user",
      account: {
        username: account.username,
        display_name: account.display_name,
        avatar_url: account.avatar_url,
        bio: account.bio ?? "",
        followers_count: 0,
        following_count: this.followingAccountsOf(account.id).length,
        posts_count: 0,
      },
      viewer_is_self: viewer.username === username,
    };
  }

  postsBy(username: string, viewerUsername: string): Post[] {
    const viewer = this.accountByUsername(viewerUsername);
    if (this.blockedEither(viewerUsername, username)) {
      throw new MockApiError("not_found", "Account not found", 404);
    }
    return this.posts
      .filter((p) => p.designer.username === username)
      .sort(
        (a, b) =>
          new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
      )
      .map((p) => this.viewPost(p, viewer.id));
  }

  savedPosts(viewerUsername: string): Post[] {
    const viewer = this.accountByUsername(viewerUsername);
    return this.posts
      .filter((p) => this.saves.has(`${viewer.id}:${p.id}`))
      .map((p) => this.viewPost(p, viewer.id));
  }

  /** The posts an account reposted (the profile Reposts tab), newest first. */
  repostedPostsBy(username: string, viewerUsername: string): Post[] {
    const viewer = this.accountByUsername(viewerUsername);
    const subject = this.accountByUsername(username);
    return this.posts
      .filter((p) => this.reposts.has(`${subject.id}:${p.id}`))
      .filter(
        (p) => subject.id === viewer.id || this.authorDiscoverable(viewer, p),
      )
      .map((p) => this.viewPost(p, viewer.id));
  }

  followersOf(designerUsername: string, viewerUsername: string): UserSummary[] {
    this.accountByUsername(designerUsername);
    // Only designers can be followed: a shopper's list is empty (api.md §5).
    if (!this.designerByUsername(designerUsername)) return [];
    const viewer = this.accountByUsername(viewerUsername);
    const own = designerUsername === viewer.username;
    return this.followerAccountsOf(designerUsername)
      .filter((a) => own || this.discoverable(viewer, a))
      .map((a) => this.summaryOf(a, viewer));
  }

  followingOf(username: string, viewerUsername: string): UserSummary[] {
    const subject = this.accountByUsername(username);
    const viewer = this.accountByUsername(viewerUsername);
    const own = subject.id === viewer.id;
    return this.followingAccountsOf(subject.id)
      .filter((a) => own || this.discoverable(viewer, a))
      .map((a) => this.summaryOf(a, viewer));
  }

  suggestedDesigners(viewerUsername: string): UserSummary[] {
    const viewer = this.accountByUsername(viewerUsername);
    return this.designers
      .filter(
        (d) =>
          d.username !== viewer.username &&
          !this.follows.has(`${viewer.id}:${d.username}`) &&
          !this.blockedEither(viewer.username, d.username) &&
          // Suggestions leave out every account not 18 or older (D72).
          [this.accountByUsername(d.username).age_band].every(
            (band) => band === "18_plus" || band === undefined,
          ),
      )
      .map((d) => this.summaryOf(this.accountByUsername(d.username), viewer));
  }

  searchDesigners(q: string, viewerUsername: string): UserSummary[] {
    const viewer = this.accountByUsername(viewerUsername);
    const needle = q.toLowerCase();
    return this.designers
      .filter(
        (d) =>
          !this.blockedEither(viewer.username, d.username) &&
          this.discoverable(viewer, this.accountByUsername(d.username)) &&
          (d.username.includes(needle) ||
            d.display_name.toLowerCase().includes(needle) ||
            (d.location?.city ?? "").toLowerCase().includes(needle) ||
            d.bio.toLowerCase().includes(needle)),
      )
      .map((d) => this.summaryOf(this.accountByUsername(d.username), viewer));
  }

  setFollow(
    viewerUsername: string,
    designerUsername: string,
    on: boolean,
  ): void {
    const viewer = this.accountByUsername(viewerUsername);
    if (!this.designerByUsername(designerUsername)) {
      throw new MockApiError("not_found", "Designer not found", 404);
    }
    const key = `${viewer.id}:${designerUsername}`;
    if (on) this.follows.add(key);
    else this.follows.delete(key);
    // No stored count to tick: followers/following counts derive from the
    // graph at read time (projectDesigner), so the profile header and the
    // followers sheet can never disagree (P1 realism pass).
  }

  // -- vault ----------------------------------------------------------------

  /** A session is its owner's, or belongs to a client of the designer's book. */
  sessionVisible(session: MeasurementSession, account: Account): boolean {
    return (
      session.customer_id === account.id ||
      this.clientBook.ownsCustomer(account.username, session.customer_id)
    );
  }

  /** What an order takes from the vault, as api/common's orderMeasurements picks it (service/orders.go). */
  orderMeasurements(
    username: string,
    picked?: MeasurementSession,
  ): OrderMeasurements {
    const account = this.accountByUsername(username);
    const list = account.measurement_template
      ? MANUAL_TEMPLATES[account.measurement_template].map((m) => m.name)
      : [];
    const typed = new Map<string, SnapshotValue>();
    const photo = new Map<string, SnapshotValue>();
    const all = new Set<string>();
    const complete = this.sessions
      .filter((s) => s.customer_id === account.id && s.status === "complete")
      .sort((a, b) => a.created_at.localeCompare(b.created_at));
    for (const session of complete) {
      for (const m of session.measurements) {
        const isTyped =
          session.method === "manual" || m.source === "manual_correction";
        all.add(m.name);
        (isTyped ? typed : photo).set(m.name, {
          name: m.name,
          value_cm: m.value_cm,
          source: isTyped ? "manual_correction" : "pipeline",
          measured_at: session.created_at,
          ...(m.to_floor ? { to_floor: true } : {}),
          ...(!isTyped &&
          lessCertain(session.id, account.measurement_template, m.name)
            ? { less_certain: true }
            : {}),
        });
      }
    }
    const named = [...all].sort();
    // The picked set's own values stand.
    for (const m of picked?.measurements ?? []) {
      const isTyped =
        picked?.method === "manual" || m.source === "manual_correction";
      const less =
        picked !== undefined &&
        !isTyped &&
        lessCertain(picked.id, account.measurement_template, m.name);
      if (!isTyped && !less) typed.delete(m.name);
      (isTyped ? typed : photo).set(m.name, {
        name: m.name,
        value_cm: m.value_cm,
        source: isTyped ? "manual_correction" : "pipeline",
        measured_at: picked?.created_at,
        ...(m.to_floor ? { to_floor: true } : {}),
        ...(less ? { less_certain: true } : {}),
      });
    }
    const rank = (name: string) =>
      list.includes(name) ? list.indexOf(name) : list.length;
    const measurements = named
      .filter(
        (name) =>
          list.length === 0 ||
          list.includes(name) ||
          picked?.measurements.some((m) => m.name === name),
      )
      .sort((a, b) => rank(a) - rank(b))
      .flatMap((name): OrderMeasurement[] => {
        const own = typed.get(name);
        const read = photo.get(name);
        if (!own) return read ? [read] : [];
        return [
          read &&
          !read.less_certain &&
          (read.measured_at ?? "") > (own.measured_at ?? "")
            ? { ...own, photo: read }
            : own,
        ];
      });
    return {
      measurements,
      missing: (list.length > 0 ? list : named).filter(
        (name) => !measurements.some((m) => m.name === name),
      ),
    };
  }

  /** The measure list the person of a set fills now: the account's own, or their entry's in a client book. */
  listOf(session: MeasurementSession): MeasurementTemplate | null {
    const owner = this.accounts.find((a) => a.id === session.customer_id);
    return owner
      ? owner.measurement_template
      : this.clientBook.listOf(session.customer_id);
  }

  sessionsFor(username: string): MeasurementSession[] {
    const account = this.accountByUsername(username);
    return this.sessions
      .filter((s) => s.customer_id === account.id)
      .sort(
        (a, b) =>
          new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
      )
      .map((s) => sessionOut(s, account.measurement_template));
  }

  createManualSession(
    username: string,
    input: {
      measurements: { name: string; value_cm: number; to_floor?: boolean }[];
      input_height_cm?: number | null;
      input_weight_kg?: number | null;
    },
    customerId?: string,
  ): MeasurementSession {
    const account = this.accountByUsername(username);
    if (!input.measurements || input.measurements.length === 0) {
      throw new MockApiError(
        "validation_failed",
        "At least one measurement is required",
        422,
      );
    }
    const height = input.input_height_cm ?? null;
    if (height !== null && !(height >= 100 && height <= 230)) {
      throw new MockApiError(
        "validation_failed",
        "Height must be 100-230 cm",
        422,
      );
    }
    const weight = input.input_weight_kg ?? null;
    if (weight !== null && !(weight >= 25 && weight <= 300)) {
      throw new MockApiError(
        "validation_failed",
        "Weight must be 25-300 kg",
        422,
      );
    }
    requireConsent(account);
    const sessionId = id("sess");
    const session: MeasurementSession = {
      id: sessionId,
      customer_id: customerId ?? account.id,
      method: "manual",
      // R130: the height and weight typed beside the tape values; an older
      // client sends none and the session carries null.
      input_height_cm: height === null ? null : Math.round(height * 10) / 10,
      input_weight_kg: weight === null ? null : Math.round(weight * 10) / 10,
      status: "complete",
      measurements: input.measurements.map((m, i) => ({
        id: `${sessionId}-m${i}`,
        session_id: sessionId,
        name: m.name,
        value_cm: m.value_cm,
        source: "pipeline",
        confidence: null,
        ...(m.to_floor ? { to_floor: true } : {}),
      })),
      weight_missing: false,
      pipeline_meta: {},
      created_at: new Date().toISOString(),
    };
    this.sessions.unshift(session);
    return deepClone(session);
  }

  /**
   * Two-photo upload path (B4, M-10/M-12): multipart image_front +
   * image_side + height → per-pose QC → pending_save session mapping the
   * customer's FULL A-10 template (A-10b mock-ahead contract) with
   * per-measurement confidence (api.md §2 v2 schema). QC failures are
   * reproduced when a pose's file name contains a QC code (designated
   * fixtures); multiple codes report the FIRST by the contract table
   * order (capture-qc.md §2), the front pose first — a pose-2 failure
   * never discards the accepted pose 1 (the 422 names the failing pose).
   */
  createCaptureSession(
    username: string,
    input: {
      input_height_cm: number;
      input_weight_kg?: number | null;
      filenameFront: string;
      filenameSide: string;
    },
    /** A designer measuring a client of their book: whose it is and which set. */
    client?: { id: string; template: MeasurementTemplate | null },
  ): MeasurementSession {
    const account = this.accountByUsername(username);
    if (
      !Number.isFinite(input.input_height_cm) ||
      input.input_height_cm < 100 ||
      input.input_height_cm > 230
    ) {
      throw new MockApiError(
        "validation_failed",
        "Height must be 100-230 cm",
        422,
      );
    }
    requireConsent(account);
    const poses: [
      pose: "front" | "side",
      name: string,
      table: [string, string][],
    ][] = [
      ["front", input.filenameFront.toLowerCase(), QC_ORDER_FRONT],
      ["side", input.filenameSide.toLowerCase(), QC_ORDER_SIDE],
    ];
    for (const [pose, name, table] of poses) {
      for (const [code, guidance] of table) {
        if (name.includes(code)) {
          throw new MockApiError(code, guidance, 422, { guidance, pose });
        }
      }
    }
    // A-10b [Decided 2026-07-30]: a scan maps the customer's FULL tailor
    // template — the mock speaks the recalibrated-pipeline contract ahead
    // of the backend (the notification_prefs mock-ahead pattern). The
    // template gate mirrors manual entry: no template, no measuring.
    const template = client ? client.template : account.measurement_template;
    if (template === null) {
      throw new MockApiError(
        "template_required",
        "Choose a measurement set first",
        409,
      );
    }
    const sessionId = id("sess");
    const scale = input.input_height_cm / 168;
    const seededResults = SCAN_RESULTS_CM[template];
    const session: MeasurementSession = {
      id: sessionId,
      customer_id: client?.id ?? account.id,
      method: "mediapipe_2d_v2",
      input_height_cm: input.input_height_cm,
      input_weight_kg: input.input_weight_kg ?? null,
      status: "pending_save",
      measurements: seededResults.map(([mName, value, confidence], i) => ({
        id: `${sessionId}-m${i}`,
        session_id: sessionId,
        name: mName,
        value_cm: Math.round(value * scale * 10) / 10,
        source: "pipeline",
        confidence,
      })),
      pipeline_meta: {
        model_version: "mp2d-v2.3",
        // capture-qc.md §3: a photo named height_suspect stands for results
        // that do not fit the typed height.
        qc: {
          thresholds_version: "mock",
          height_suspect: `${input.filenameFront} ${input.filenameSide}`
            .toLowerCase()
            .includes("height_suspect"),
        },
        weight_missing: input.input_weight_kg == null,
      },
      weight_missing: input.input_weight_kg == null,
      created_at: new Date().toISOString(),
    };
    noteScan(sessionId, template);
    this.sessions.unshift(session);
    return sessionOut(session, template);
  }

  /** "Save to vault" — flips pending_save → complete (flows/vault.md §1). */
  saveSession(sessionId: string, username: string): MeasurementSession {
    const account = this.accountByUsername(username);
    const session = this.sessions.find(
      (s) => s.id === sessionId && this.sessionVisible(s, account),
    );
    if (!session) throw new MockApiError("not_found", "Session not found", 404);
    if (session.status !== "pending_save") {
      throw new MockApiError(
        "invalid_transition",
        "Only unsaved capture results can be saved",
        409,
      );
    }
    session.status = "complete";
    return sessionOut(session, this.listOf(session));
  }

  /**
   * PLAT-004 / F2-9 export — pdf or csv per the api.md contract; the mock
   * returns an inline data URL where the backend will return a signed URL.
   */
  sessionExport(
    sessionId: string,
    username: string,
    format: "csv" | "pdf",
    unit: "cm" | "in" = "in",
  ): { url: string; format: string } {
    const session = this.session(sessionId, username);
    const { measurements } = session;
    if (format === "pdf") {
      const inches = unit === "in";
      const length = (cm: number) =>
        inches ? `${(cm / 2.54).toFixed(1)} in` : `${cm.toFixed(1)} cm`;
      const height = session.input_height_cm;
      const pdf = minimalPdf([
        "Apparule — measurements",
        `Captured ${new Date(session.created_at).toDateString()}`,
        ...(height === null ? [] : [`Height ${length(height)}`]),
        "",
        ...measurements.map(
          (m) => `${m.name.replace(/_/g, " ")}: ${length(m.value_cm)}`,
        ),
      ]);
      return {
        url: `data:application/pdf;base64,${pdf.toString("base64")}`,
        format,
      };
    }
    const rows = [
      "name,value_cm,source,confidence,measured_to",
      ...measurements.map(
        (m) =>
          `${m.name},${m.value_cm},${m.source},${m.confidence ?? ""},${m.to_floor ? "floor" : ""}`,
      ),
    ].join("\n");
    return {
      url: `data:text/csv;base64,${Buffer.from(rows, "utf8").toString("base64")}`,
      format,
    };
  }

  session(sessionId: string, username: string): MeasurementSession {
    const account = this.accountByUsername(username);
    const session = this.sessions.find(
      (s) => s.id === sessionId && this.sessionVisible(s, account),
    );
    // cross-tenant access reads as not_found, never 403 (openapi.yaml)
    if (!session) throw new MockApiError("not_found", "Session not found", 404);
    return sessionOut(session, this.listOf(session));
  }

  appendCorrections(
    sessionId: string,
    username: string,
    corrections: { name: string; value_cm: number; to_floor?: boolean }[],
  ): MeasurementSession {
    const account = this.accountByUsername(username);
    const session = this.sessions.find(
      (s) => s.id === sessionId && this.sessionVisible(s, account),
    );
    if (!session) throw new MockApiError("not_found", "Session not found", 404);
    // flows/vault.md §2: the API holds every value to 10-200 cm.
    if (corrections.some((c) => !(c.value_cm >= 10 && c.value_cm <= 200))) {
      throw new MockApiError(
        "validation_failed",
        "Values must be 10-200 cm",
        422,
      );
    }
    for (const c of corrections) {
      session.measurements.push({
        id: id("m"),
        session_id: sessionId,
        name: c.name,
        value_cm: c.value_cm,
        source: "manual_correction",
        confidence: null,
        ...(c.to_floor ? { to_floor: true } : {}),
      });
    }
    return sessionOut(session, this.listOf(session));
  }

  deleteSession(sessionId: string, username: string): void {
    const account = this.accountByUsername(username);
    const exists = this.sessions.some(
      (s) => s.id === sessionId && this.sessionVisible(s, account),
    );
    if (!exists) throw new MockApiError("not_found", "Session not found", 404);
    this.sessions = this.sessions.filter((s) => s.id !== sessionId);
  }

  // -- orders ---------------------------------------------------------------

  ordersFor(
    username: string,
    role: "customer" | "designer",
  ): CommissionRequest[] {
    const account = this.accountByUsername(username);
    const designer = this.designerByUsername(username);
    // The list carries no shipping, as the API's does: the order's own read does.
    return deepClone(
      this.orders
        .filter((o) =>
          role === "customer"
            ? o.customer.id === account.id
            : designer !== undefined && o.designer.id === designer.id,
        )
        .sort(
          (a, b) =>
            new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
        )
        .map((o) => ({ ...o, shipping: undefined })),
    );
  }

  order(orderId: string, username: string): CommissionRequest {
    const account = this.accountByUsername(username);
    const designer = this.designerByUsername(username);
    const order = this.orders.find(
      (o) =>
        o.id === orderId &&
        (o.customer.id === account.id ||
          (designer !== undefined && o.designer.id === designer.id)),
    );
    // party-only; others get 404 (openapi.yaml)
    if (!order) throw new MockApiError("not_found", "Order not found", 404);
    const out = this.shippingView(order, username);
    const review = this.orderReviews.find((r) => r.order_id === order.id);
    out.reviewed = review !== undefined;
    // Like the API, the one-order read carries `review` only once one is left.
    if (review) out.review = this.reviewOut(review, username);
    else delete out.review;
    const shipped = order.events.find((e) => e.kind === "shipped");
    // The clock starts at the carrier's delivery when it reported one, else at shipping.
    const arrived = order.shipping?.events.find(
      (e) => e.status === "delivered",
    );
    const start = arrived?.occurred_at ?? shipped?.created_at;
    out.auto_release_at =
      order.status === "shipped" && start
        ? new Date(new Date(start).getTime() + AUTO_RELEASE_MS).toISOString()
        : null;
    return out;
  }

  // -- reviews (R48) --------------------------------------------------------

  private reviewOut(r: MockReview, viewer: string): Review {
    const { designer_username, hidden, ...review } = r;
    void hidden;
    return {
      ...deepClone(review),
      mine: r.reviewer.username === viewer,
      can_reply: designer_username === viewer && r.reply === null,
    };
  }

  createReview(
    orderId: string,
    username: string,
    input: { rating?: number; body?: string; photo_ids?: string[] },
  ): Review {
    const order = this.orderAsCustomer(orderId, username);
    const rating = input.rating ?? 0;
    const body = (input.body ?? "").trim();
    const photoIds = input.photo_ids ?? [];
    if (!Number.isInteger(rating) || rating < 1 || rating > 5) {
      throw new MockApiError(
        "validation_failed",
        "rating must be from 1 to 5",
        422,
      );
    }
    if (body.length < 1 || body.length > 1000) {
      throw new MockApiError(
        "validation_failed",
        "Write 1 to 1000 characters about the order",
        422,
      );
    }
    if (photoIds.length > 3 || new Set(photoIds).size !== photoIds.length) {
      throw new MockApiError(
        "validation_failed",
        "A review takes up to 3 photos",
        422,
      );
    }
    if (order.status !== "delivered") {
      throw new MockApiError(
        "not_delivered",
        "You can review an order once it is delivered",
        409,
      );
    }
    if (!order.payment || order.payment.state === "refunded") {
      throw new MockApiError(
        "not_a_buyer",
        "Only a shopper who paid for the order can review it",
        409,
      );
    }
    if (this.orderReviews.some((r) => r.order_id === order.id)) {
      throw new MockApiError(
        "already_reviewed",
        "You already reviewed this order",
        409,
      );
    }
    for (const photo of photoIds) this.getMedia(photo);
    const review: MockReview = {
      id: id("rev"),
      order_id: order.id,
      rating,
      body,
      photos: photoIds.map((photo) => ({
        id: photo,
        url: `/api/mock/v1/media/${photo}`,
        width: 1200,
        height: 1600,
      })),
      reviewer: { username, avatar_url: null },
      reply: null,
      post_id: order.post.id,
      created_at: new Date().toISOString(),
      designer_username: order.designer.username,
      hidden: false,
    };
    this.orderReviews.unshift(review);
    this.notify({
      account_id: order.designer.id,
      kind: "status_change",
      payload_ref: order.id,
      text: `${username} rated order #${order.order_number} ${rating} out of 5`,
      actor: { username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    return this.reviewOut(review, username);
  }

  replyToReview(reviewId: string, username: string, body: string): Review {
    const review = this.orderReviews.find(
      (r) => r.id === reviewId && !r.hidden,
    );
    if (!review || review.designer_username !== username) {
      throw new MockApiError("not_found", "Review not found", 404);
    }
    const text = body.trim();
    if (text.length < 1 || text.length > 1000) {
      throw new MockApiError(
        "validation_failed",
        "Write 1 to 1000 characters in reply",
        422,
      );
    }
    if (review.reply) {
      throw new MockApiError(
        "already_replied",
        "You already replied to this review",
        409,
      );
    }
    review.reply = { body: text, created_at: new Date().toISOString() };
    return this.reviewOut(review, username);
  }

  reviewsOf(
    scope: { designer: string } | { post: string },
    viewer: string,
  ): ReviewPage {
    const shown = this.orderReviews
      .filter((r) =>
        "designer" in scope
          ? r.designer_username === scope.designer
          : r.post_id === scope.post,
      )
      .filter((r) => !r.hidden)
      .sort((a, b) => b.created_at.localeCompare(a.created_at));
    return {
      summary: ratingOf(shown),
      items: shown.map((r) => this.reviewOut(r, viewer)),
      next_cursor: null,
    };
  }

  /** Staff hide_review: the review shows nowhere and leaves the rating. */
  hideReview(reviewId: string) {
    const review = this.orderReviews.find((r) => r.id === reviewId);
    if (review) review.hidden = true;
  }

  setPendingCheckoutReference(
    orderId: string,
    customerUsername: string,
    reference: string,
  ): void {
    const order = this.orderAsCustomer(orderId, customerUsername);
    if (order.status !== "quoted") {
      throw new MockApiError(
        "payment_not_pending",
        "This payment is not pending",
        409,
      );
    }
    this.pendingCheckoutReferences.set(orderId, reference);
  }

  verifyPendingPayment(
    orderId: string,
    customerUsername: string,
    reference: string,
  ): { status: "pending" } {
    const order = this.orderAsCustomer(orderId, customerUsername);
    if (order.status !== "quoted") {
      throw new MockApiError(
        "payment_not_pending",
        "This payment is not pending",
        409,
      );
    }
    const currentReference = this.pendingCheckoutReferences.get(orderId);
    if (!currentReference) {
      throw new MockApiError(
        "payment_not_pending",
        "This payment is not pending",
        409,
      );
    }
    if (reference !== currentReference) {
      throw new MockApiError(
        "payment_reference_mismatch",
        "Payment reference did not match",
        409,
      );
    }
    return { status: "pending" };
  }

  createRequest(
    customerUsername: string,
    postId: string,
    input: {
      session_id?: string;
      photo_measures?: string[];
      notes?: string;
      fabric?: string;
      colour?: string;
      budget_cents?: number;
      target_date?: string;
      delivery: CommissionRequest["delivery"];
    },
  ): CommissionRequest {
    const customer = this.accountByUsername(customerUsername);
    const post = this.posts.find((p) => p.id === postId);
    if (!post) throw new MockApiError("not_found", "Post not found", 404);
    // A-2 gate: posts of non-KYC (or KYC-lapsed) designers don't accept
    // requests (flows/designer.md §1).
    const postDesigner = this.designerByUsername(post.designer.username);
    if (!postDesigner || postDesigner.payout_account.kyc_state !== "verified") {
      throw new MockApiError(
        "post_unavailable",
        "This outfit is no longer available",
        409,
      );
    }
    // Three escrow-timeout strikes in 90 days pause the designer's posts until staff clear it (flows/designer.md §3).
    if (this.accountByUsername(post.designer.username).designer.paused_at) {
      throw new MockApiError(
        "post_unavailable",
        "This outfit is no longer available",
        409,
      );
    }
    const picked = this.sessions.find(
      (s) => s.id === input.session_id && s.customer_id === customer.id,
    );
    const taken = this.orderMeasurements(customerUsername, picked);
    const values = taken.measurements.map(({ photo, ...typed }) =>
      photo && input.photo_measures?.includes(typed.name) ? photo : typed,
    );
    if (
      (input.session_id && picked?.status !== "complete") ||
      values.length === 0
    ) {
      throw new MockApiError(
        "snapshot_invalid",
        "The selected measurement session is not usable",
        422,
      );
    }
    const openStates: OrderStatus[] = [
      "requested",
      "quoted",
      "paid",
      "in_progress",
      "shipped",
      "disputed",
    ];
    const open = this.orders.filter(
      (o) => o.customer.id === customer.id && openStates.includes(o.status),
    );
    if (open.some((o) => o.post.id === postId)) {
      throw new MockApiError(
        "duplicate_request",
        "You already have an open request for this outfit",
        409,
      );
    }
    if (open.length >= 10) {
      throw new MockApiError(
        "rate_limited",
        "You have too many open requests",
        429,
      );
    }
    const requiredDelivery: (keyof CommissionRequest["delivery"])[] = [
      "recipient_name",
      "phone",
      "line1",
      "city",
      "state",
      "country",
    ];
    if (!input.delivery || requiredDelivery.some((k) => !input.delivery[k])) {
      throw new MockApiError(
        "validation_failed",
        "Delivery address is incomplete",
        422,
      );
    }
    const orderId = id("req");
    const now = new Date().toISOString();
    const order: CommissionRequest = {
      id: orderId,
      order_number: `APR-${this.orderCounter++}`,
      post: {
        id: post.id,
        caption: post.caption,
        thumb_url: post.media[0]?.url ?? "",
      },
      customer: {
        id: customer.id,
        username: customer.username,
        avatar_url: customer.avatar_url,
      },
      designer: {
        id: post.designer.id,
        username: post.designer.username,
        avatar_url: post.designer.avatar_url,
      },
      status: "requested",
      notes: input.notes ?? "",
      fabric: input.fabric ?? "",
      colour: input.colour ?? "",
      budget_cents: input.budget_cents ?? null,
      quote_cents: null,
      currency: "NGN",
      due_at: null,
      target_date: input.target_date ?? null,
      tracking: null,
      decline_reason: null,
      dispute: null,
      delivery: input.delivery,
      snapshot: {
        id: id("snap"),
        request_id: orderId,
        values: {
          method: values.some((v) => v.source === "pipeline")
            ? "mediapipe_2d_v2"
            : "manual",
          measured_at: values
            .map((v) => v.measured_at ?? "")
            .sort()
            .at(-1),
          // frozen copy — vault changes never mutate an order
          measurements: values,
          ...(taken.missing.length > 0 ? { missing: taken.missing } : {}),
        },
        created_at: now,
      },
      events: [
        {
          id: id("evt"),
          request_id: orderId,
          kind: "requested",
          actor: "customer",
          created_at: now,
        },
      ],
      payment: null,
      created_at: now,
    };
    Object.assign(order, withOrderContract(order));
    this.orders.unshift(order);
    this.notify({
      account_id: order.designer.id,
      kind: "status_change",
      payload_ref: order.id,
      text: `${customer.username} requested ${post.caption.split(" — ")[0]} (#${order.order_number})`,
      actor: { username: customer.username, avatar_url: customer.avatar_url },
      thumb_url: order.post.thumb_url,
    });
    return deepClone(order);
  }

  /** Customer withdraws (requested) or rejects the quote (quoted). */
  cancel(orderId: string, customerUsername: string): CommissionRequest {
    const order = this.orderAsCustomer(orderId, customerUsername);
    this.transition(order, "cancelled", "customer");
    this.notify({
      account_id: order.designer.id,
      kind: "status_change",
      payload_ref: order.id,
      text: `${order.customer.username} cancelled request #${order.order_number}`,
      actor: { username: order.customer.username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    return deepClone(order);
  }

  private transition(
    order: CommissionRequest,
    to: OrderStatus,
    actor: "customer" | "designer" | "system" | "moderator",
  ): void {
    if (!canTransition(order.status, to)) {
      throw new MockApiError(
        "invalid_transition",
        `Cannot move an order from ${order.status} to ${to}`,
        409,
      );
    }
    order.status = to;
    order.fee_refunded = feeRefunded(to);
    // The refund opens only while the order is unshipped.
    order.refund_open = false;
    order.events.push({
      id: id("evt"),
      request_id: order.id,
      kind: to,
      actor,
      created_at: new Date().toISOString(),
    });
  }

  private orderAsDesigner(
    orderId: string,
    username: string,
  ): CommissionRequest {
    const designer = this.designerByUsername(username);
    const order = this.orders.find((o) => o.id === orderId);
    if (!order || !designer || order.designer.id !== designer.id) {
      throw new MockApiError("not_found", "Order not found", 404);
    }
    return order;
  }

  private orderAsCustomer(
    orderId: string,
    username: string,
  ): CommissionRequest {
    const account = this.accountByUsername(username);
    const order = this.orders.find(
      (o) => o.id === orderId && o.customer.id === account.id,
    );
    if (!order) throw new MockApiError("not_found", "Order not found", 404);
    return order;
  }

  quote(
    orderId: string,
    designerUsername: string,
    quoteCents: number,
    dueAt: string,
  ): CommissionRequest {
    const order = this.orderAsDesigner(orderId, designerUsername);
    if (!Number.isInteger(quoteCents) || quoteCents <= 0) {
      throw new MockApiError(
        "validation_failed",
        "quote_cents must be a positive integer",
        422,
      );
    }
    if (order.status !== "quoted") {
      // Requote is allowed while `quoted` — replaces the quote without a
      // transition (flows/designer.md §2); otherwise requested → quoted.
      this.transition(order, "quoted", "designer");
    }
    order.quote_cents = quoteCents;
    order.due_at = dueAt;
    this.notify({
      account_id: order.customer.id,
      kind: "quote",
      payload_ref: order.id,
      text: `${order.designer.username} quoted your request #${order.order_number}`,
      actor: { username: order.designer.username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    return deepClone(order);
  }

  decline(
    orderId: string,
    designerUsername: string,
    reason: DeclineReason,
  ): CommissionRequest {
    const order = this.orderAsDesigner(orderId, designerUsername);
    if (!reason) {
      throw new MockApiError(
        "validation_failed",
        "Decline reason is required",
        422,
      );
    }
    this.transition(order, "declined", "designer");
    order.decline_reason = reason;
    this.notify({
      account_id: order.customer.id,
      kind: "status_change",
      payload_ref: order.id,
      text: `${order.designer.username} declined request #${order.order_number}`,
      actor: { username: order.designer.username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    return deepClone(order);
  }

  setStatus(
    orderId: string,
    designerUsername: string,
    status: "in_progress" | "shipped",
    tracking?: string,
  ): CommissionRequest {
    const order = this.orderAsDesigner(orderId, designerUsername);
    this.transition(order, status, "designer");
    if (status === "shipped" && order.shipping?.selected) {
      // The label is bought with the chosen rate; its tracking number is the order's.
      const number = `MK${order.order_number.replace(/\D/g, "")}`;
      order.shipping.carrier = "mock";
      order.shipping.tracking_number = number;
      order.shipping.label_url = `https://labels.apparule.invalid/${number}.pdf`;
      order.shipping.label_format = "PDF";
      order.shipping.tracking_url = `https://track.apparule.invalid/${number}`;
      if (order.shipping.international) {
        order.shipping.invoice_url = `https://labels.apparule.invalid/${number}-invoice.pdf`;
      }
      // The carrier reweighs: a parcel packed heavier than the garment's estimate costs more.
      const estimate = defaultParcel(
        order.shipping.parcel.garment_type,
      ).weight_g;
      const paid = rateTotal(order.shipping.selected);
      order.shipping.label_cents = Math.round(
        (paid * Math.max(order.shipping.parcel.weight_g, estimate)) / estimate,
      );
      order.shipping.labelled_at = new Date().toISOString();
      order.shipping.status = "label_created";
      tracking = number;
    }
    if (status === "shipped" && tracking) order.tracking = tracking;
    this.notify({
      account_id: order.customer.id,
      kind: "status_change",
      payload_ref: order.id,
      text:
        status === "in_progress"
          ? `${order.designer.username} started work on your order #${order.order_number}`
          : `Order #${order.order_number} shipped${tracking ? ` — ${tracking}` : ""}`,
      actor: { username: order.designer.username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    return deepClone(order);
  }

  pay(
    orderId: string,
    customerUsername: string,
  ): CommissionRequest & { checkout: PayCheckout } {
    const order = this.orderAsCustomer(orderId, customerUsername);
    if (order.quote_cents === null) {
      throw new MockApiError("invalid_transition", "Order has no quote", 409);
    }
    // Once shipping was quoted the shopper pays the quote plus the chosen rate.
    let shippingCents = 0;
    let insuranceCents = 0;
    if (order.shipping) {
      const rate = order.shipping.selected;
      if (!rate) {
        throw new MockApiError(
          "shipping_required",
          "Choose how your order ships before paying",
          409,
        );
      }
      if (new Date(rate.expires_at).getTime() <= Date.now()) {
        throw new MockApiError(
          "shipping_expired",
          "That shipping price has expired; get new quotes",
          409,
        );
      }
      shippingCents = rateTotal(rate);
      insuranceCents = rate.insurance_cents;
    }
    this.transition(order, "paid", "customer");
    // charge.success lands directly in held (Paystack capture model)
    order.payment = withPaymentContract({
      id: id("pay"),
      request_id: order.id,
      provider: "paystack",
      state: "held",
      currency: order.currency,
      amount_cents: order.quote_cents + shippingCents,
      // 10% of the goods (A-1): shipping pays the carrier
      platform_fee_cents: Math.round(order.quote_cents * 0.1),
      shipping_cents: shippingCents,
      insurance_cents: insuranceCents,
    });
    // The API answers POST /pay with the checkout to open; the mock needs no redirect, so it holds at once and
    // still answers the same fields (the stack's order stays quoted until the provider settles it).
    const checkout: PayCheckout = {
      provider: "paystack",
      reference: `mock_${order.id}`,
      amount_cents: order.payment.amount_cents,
      currency: order.currency,
      shipping_cents: shippingCents,
      insurance_cents: insuranceCents,
      email: `${customerUsername}@mock.apparule.test`,
      public_key: "pk_test_mock",
      url: `/orders/paid?ref=mock_${order.id}`,
    };
    return { ...this.shippingView(order, customerUsername), checkout };
  }

  shipFroms = new Map<string, ShippingAddress>();

  getShipFrom(username: string): ShippingAddress | null {
    if (!this.designerByUsername(username)) {
      throw new MockApiError("forbidden", "You can't do that", 403);
    }
    return this.shipFroms.get(username) ?? null;
  }

  setShipFrom(username: string, address: ShippingAddress): ShippingAddress {
    if (!this.designerByUsername(username)) {
      throw new MockApiError("forbidden", "You can't do that", 403);
    }
    const errors = validateAddress(address);
    if (errors.length) {
      throw addressError("The ship-from address needs fixing", errors);
    }
    this.shipFroms.set(username, deepClone(address));
    return address;
  }

  /** What a viewer may see of an order's shipping: a shopper gets no label and only the pickup city. */
  private shippingView(order: CommissionRequest, viewer: string) {
    const out = deepClone(order);
    if (out.shipping && out.customer.username === viewer) {
      out.shipping.label_url = null;
      out.shipping.invoice_url = null;
      out.shipping.label_format = null;
      delete out.shipping.label_cents;
      delete out.shipping.labelled_at;
      const f = out.shipping.ship_from;
      out.shipping.ship_from = {
        city: f.city,
        state: f.state,
        country: f.country,
      };
    }
    return out;
  }

  orderFor(orderId: string, username: string): CommissionRequest {
    return this.shippingView(this.order(orderId, username), username);
  }

  quoteShipping(orderId: string, customerUsername: string): CommissionRequest {
    const order = this.orderAsCustomer(orderId, customerUsername);
    if (order.status !== "quoted" || order.quote_cents === null) {
      throw new MockApiError(
        "invalid_transition",
        "Shipping is quoted once the designer has priced the order",
        409,
      );
    }
    const from = this.shipFroms.get(order.designer.username);
    if (!from) {
      throw new MockApiError(
        "ship_from_missing",
        "The designer hasn't added a ship-from address yet",
        409,
      );
    }
    const to: ShippingAddress = {
      name: order.delivery.recipient_name,
      phone: order.delivery.phone,
      line1: order.delivery.line1,
      line2: order.delivery.line2,
      city: order.delivery.city,
      state: order.delivery.state,
      postal_code: order.delivery.postal_code ?? "",
      country: order.delivery.country,
    };
    const errors = validateAddress(to);
    if (errors.length) {
      throw addressError(
        "Your delivery address needs fixing before shipping can be quoted",
        errors,
      );
    }
    const international = from.country !== to.country;
    const garment = guessGarment(order.post.caption);
    const parcel = order.shipping?.parcel ?? defaultParcel(garment);
    const customsFor = international
      ? order.shipping?.customs.length
        ? order.shipping.customs
        : defaultCustoms(
            order.post.caption,
            garment,
            order.fabric ?? "",
            from.country,
            order.quote_cents,
          )
      : [];
    // Every parcel is insured at its declared value, never above the order's price (R58).
    const declared = declaredTotal(customsFor);
    const insured =
      international && declared !== null && declared < order.quote_cents
        ? declared
        : order.quote_cents;
    order.shipping = {
      ship_from: from,
      ship_to: to,
      parcel,
      customs: customsFor,
      international,
      currency: order.currency,
      rates: quoteRates(
        from.country,
        to.country,
        parcel,
        order.currency,
        new Date(),
        insured,
      ),
      selected: null,
      ...(() => {
        const d = duties(international, to.country, false);
        return { duties_payer: d.payer, duties_note: d.note };
      })(),
      carrier: null,
      tracking_number: null,
      label_url: null,
      status: "quoted",
      events: [],
    };
    return this.shippingView(order, customerUsername);
  }

  selectShipping(
    orderId: string,
    customerUsername: string,
    rateId: string,
  ): CommissionRequest {
    const order = this.orderAsCustomer(orderId, customerUsername);
    const rate = order.shipping?.rates.find((r) => r.id === rateId);
    if (order.status !== "quoted" || !order.shipping) {
      throw new MockApiError(
        "shipping_not_quoted",
        "Ask for shipping quotes first",
        409,
      );
    }
    if (!rate) {
      throw new MockApiError("validation_failed", "Unknown shipping rate", 422);
    }
    order.shipping.selected = rate;
    order.shipping.status = "selected";
    return this.shippingView(order, customerUsername);
  }

  updateDelivery(
    orderId: string,
    customerUsername: string,
    delivery: CommissionRequest["delivery"],
  ): CommissionRequest {
    const order = this.orderAsCustomer(orderId, customerUsername);
    const errors = validateAddress({
      name: delivery.recipient_name,
      phone: delivery.phone,
      line1: delivery.line1,
      city: delivery.city,
      state: delivery.state,
      postal_code: delivery.postal_code,
      country: delivery.country,
    });
    if (errors.length) {
      throw addressError("The delivery address needs fixing", errors);
    }
    if (order.status !== "requested" && order.status !== "quoted") {
      throw new MockApiError(
        "invalid_transition",
        "The delivery address can't change after payment",
        409,
      );
    }
    order.delivery = deepClone(delivery);
    order.shipping = null;
    return this.shippingView(order, customerUsername);
  }

  /** Staff reporting: labels that cost other than the shipping paid (the mock carrier reweighs a parcel packed over its estimate). */
  shippingVariance(username: string) {
    if (!this.accountByUsername(username).is_staff) {
      throw new MockApiError("forbidden", "Reporting is staff-only", 403);
    }
    const items = this.orders.flatMap((o) => {
      const sh = o.shipping;
      const paid = o.payment?.shipping_cents ?? 0;
      if (!sh?.tracking_number || sh.label_cents === undefined) return [];
      const variance = sh.label_cents - paid;
      return variance === 0
        ? []
        : [
            {
              request_id: o.id,
              order_number: o.order_number,
              currency: o.currency,
              paid_cents: paid,
              label_cents: sh.label_cents,
              variance_cents: variance,
              at: sh.labelled_at ?? o.created_at,
            },
          ];
    });
    const totals: Record<string, number> = {};
    for (const i of items) {
      totals[i.currency] = (totals[i.currency] ?? 0) + i.variance_cents;
    }
    return { items, totals };
  }

  /** What a quote was priced for changed: the rates and the shopper's choice are dropped so they are quoted again. */
  private requote(order: CommissionRequest): void {
    if (order.status === "quoted" && order.shipping) {
      order.shipping.rates = [];
      order.shipping.selected = null;
      order.shipping.status = "quoted";
    }
  }

  /** The designer corrects the parcel estimate. */
  setShippingParcel(
    orderId: string,
    designerUsername: string,
    parcel: ShippingParcel,
  ): CommissionRequest {
    const order = this.orderAsDesigner(orderId, designerUsername);
    const errors = validateParcel(parcel);
    if (errors.length) {
      throw addressError("The parcel needs fixing", errors, "parcel_invalid");
    }
    if (!order.shipping) {
      throw new MockApiError(
        "shipping_not_quoted",
        "The shopper has not asked for shipping yet",
        409,
      );
    }
    this.requote(order);
    order.shipping.parcel = deepClone(parcel);
    return this.shippingView(order, designerUsername);
  }

  /** The designer confirms the customs declaration. */
  setShippingCustoms(
    orderId: string,
    designerUsername: string,
    items: CustomsItem[],
  ): CommissionRequest {
    const order = this.orderAsDesigner(orderId, designerUsername);
    const checked = validateCustoms(items, order.quote_cents ?? 0);
    if (checked.errors.length) {
      throw addressError(
        "The customs declaration needs fixing",
        checked.errors,
        "customs_invalid",
      );
    }
    if (!order.shipping) {
      throw new MockApiError(
        "shipping_not_quoted",
        "The shopper has not asked for shipping yet",
        409,
      );
    }
    this.requote(order);
    order.shipping.customs = checked.items;
    return this.shippingView(order, designerUsername);
  }

  /** Mock only: the carrier reports the next step of the parcel (a webhook, in the API). */
  advanceTracking(orderId: string): CommissionRequest {
    const order = this.orders.find((o) => o.id === orderId);
    const sh = order?.shipping;
    if (!order || !sh?.tracking_number) {
      throw new MockApiError("not_found", "No parcel to track", 404);
    }
    const event = nextEvent(sh.events.length + 1, new Date());
    if (!event) return deepClone(order);
    sh.events.push(event);
    sh.status = event.status;
    this.notify({
      account_id: order.customer.id,
      kind: "status_change",
      payload_ref: order.id,
      text: `Order #${order.order_number}: ${event.description.toLowerCase()}`,
      actor: { username: order.designer.username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    // A delivery by the carrier starts the auto-release clock; the order stays
    // shipped and the payment held until the shopper confirms or the clock runs out.
    return deepClone(order);
  }

  confirmDelivery(
    orderId: string,
    customerUsername: string,
  ): CommissionRequest {
    const order = this.orderAsCustomer(orderId, customerUsername);
    if (order.status === "disputed") {
      throw new MockApiError(
        "under_dispute",
        "Support is settling this dispute; the payment stays held until they do",
        409,
      );
    }
    this.transition(order, "delivered", "customer");
    if (order.payment) order.payment.state = "released";
    this.notify({
      account_id: order.designer.id,
      kind: "payout",
      payload_ref: order.id,
      text: `Payout released for order #${order.order_number}`,
      actor: { username: order.customer.username, avatar_url: null },
      thumb_url: order.post.thumb_url,
    });
    return this.shippingView(order, customerUsername);
  }

  dispute(
    orderId: string,
    username: string,
    reason: DisputeReason,
    detail?: string,
  ): CommissionRequest {
    // either party (order-lifecycle §2)
    const account = this.accountByUsername(username);
    const designer = this.designerByUsername(username);
    const order = this.orders.find(
      (o) =>
        o.id === orderId &&
        (o.customer.id === account.id ||
          (designer !== undefined && o.designer.id === designer.id)),
    );
    if (!order) throw new MockApiError("not_found", "Order not found", 404);
    // The one-tap refund: the shopper's, once the order is 14 days past due_at.
    if (
      reason === "overdue" &&
      (order.customer.id !== account.id || !order.refund_open)
    ) {
      throw new MockApiError(
        "refund_not_open",
        "A refund can be requested 14 days after the due date",
        409,
      );
    }
    this.transition(
      order,
      "disputed",
      order.customer.id === account.id ? "customer" : "designer",
    );
    order.dispute = { reason, detail: detail ?? null };
    return deepClone(order);
  }

  messagesFor(orderId: string, username: string): ThreadMessage[] {
    this.order(orderId, username); // party check
    const thread = this.messages
      .filter((m) => m.request_id === orderId)
      .sort(
        (a, b) =>
          new Date(a.created_at).getTime() - new Date(b.created_at).getTime(),
      );
    return deepClone(
      thread.map((m) => {
        const quoted = m.reply_to_id
          ? thread.find((q) => q.id === m.reply_to_id)
          : undefined;
        return quoted
          ? { ...m, reply_to: this.threadQuote(quoted, orderId) }
          : m;
      }),
    );
  }

  /** The quote a reply carries: the text, else "Photo" or "N photos", and who wrote it. */
  private threadQuote(
    quoted: ThreadMessage,
    orderId: string,
  ): NonNullable<ThreadMessage["reply_to"]> {
    const order = this.orders.find((o) => o.id === orderId)!;
    const author =
      quoted.author_id === order.designer.id
        ? this.accounts.find((a) => a.username === order.designer.username)
        : this.accounts.find((a) => a.id === quoted.author_id);
    const photos = quoted.attachments?.length ?? (quoted.image_url ? 1 : 0);
    const text =
      quoted.body.length > 120 ? `${quoted.body.slice(0, 120)}…` : quoted.body;
    return {
      id: quoted.id,
      ...(author
        ? {
            sender: {
              id: author.id,
              username: author.username,
              display_name: author.display_name,
              avatar_url: author.avatar_url,
            },
          }
        : {}),
      kind: photos > 0 ? "image" : "text",
      preview: text || (photos > 1 ? `${photos} photos` : "Photo"),
      deleted: false,
    };
  }

  addMessage(
    orderId: string,
    username: string,
    body: string,
    imageUrl: string | null,
    extra: { mediaIds?: string[]; replyToId?: string | null } = {},
  ): ThreadMessage {
    this.order(orderId, username); // party check
    const mediaIds =
      extra.mediaIds && extra.mediaIds.length > 0 ? extra.mediaIds : [];
    if (
      mediaIds.length > 10 ||
      new Set(mediaIds).size !== mediaIds.length ||
      (mediaIds.length === 0 && !body) ||
      body.length > 1000
    ) {
      throw new MockApiError(
        "validation_failed",
        "Message body must be 1-1000 characters",
        422,
      );
    }
    for (const mediaId of mediaIds) this.getMedia(mediaId);
    if (
      extra.replyToId &&
      !this.messages.some(
        (m) => m.id === extra.replyToId && m.request_id === orderId,
      )
    ) {
      throw new MockApiError(
        "validation_failed",
        "You can only reply to a message in this thread",
        422,
      );
    }
    const account = this.accountByUsername(username);
    const designer = this.designerByUsername(username);
    const order = this.orders.find((o) => o.id === orderId)!;
    const authorIsDesigner =
      designer !== undefined && order.designer.id === designer.id;
    const message: ThreadMessage = {
      id: id("msg"),
      request_id: orderId,
      author_id: authorIsDesigner ? designer.id : account.id,
      body,
      image_url: mediaIds[0] ? `/api/mock/v1/media/${mediaIds[0]}` : imageUrl,
      ...(mediaIds.length > 0
        ? {
            attachments: mediaIds.map((mediaId) => ({
              id: mediaId,
              url: `/api/mock/v1/media/${mediaId}`,
            })),
          }
        : {}),
      reply_to_id: extra.replyToId ?? null,
      created_at: new Date().toISOString(),
    };
    this.messages.push(message);
    // Scripted counterparty reply (once per thread) — gives the MI-17
    // "responding…" indicator a real payoff in TEST_MODE.
    if (!authorIsDesigner && !this.autoReplied.has(orderId)) {
      this.autoReplied.add(orderId);
      this.messages.push({
        id: id("msg"),
        request_id: orderId,
        author_id: order.designer.id,
        body: "Got it — thanks! I'll take a look and reply properly shortly.",
        image_url: null,
        created_at: new Date(Date.now() + 1).toISOString(),
      });
    }
    const [saved] = this.messagesFor(orderId, username).filter(
      (m) => m.id === message.id,
    );
    return deepClone(saved ?? message);
  }

  // -- notifications --------------------------------------------------------

  notificationsFor(username: string): Notification[] {
    const account = this.accountByUsername(username);
    // A held account (13 to 17, no parent's approval) lists only its parent
    // approval notices, as the API does.
    const held =
      account.age_band === "13_17" &&
      account.parent_consent?.state !== "approved";
    return deepClone(
      this.notifications
        .filter(
          (n) =>
            n.account_id === account.id ||
            n.account_id === this.designerByUsername(username)?.id,
        )
        .filter((n) => !held || PARENT_CONSENT_NOTICES.includes(n.kind))
        .sort(
          (a, b) =>
            new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
        )
        // model.Notification always sends params (the values its text is built from).
        .map((n) => ({ params: {}, ...n })),
    );
  }

  markNotificationsRead(username: string, ids?: string[]): void {
    const account = this.accountByUsername(username);
    const designerId = this.designerByUsername(username)?.id;
    const now = new Date().toISOString();
    for (const n of this.notifications) {
      const mine = n.account_id === account.id || n.account_id === designerId;
      if (mine && (!ids || ids.includes(n.id)) && n.read_at === null) {
        n.read_at = now;
      }
    }
  }

  /** DELETE /notifications/{id}: own rows only; a missing or foreign id is a no-op. */
  deleteNotification(username: string, id: string): void {
    const account = this.accountByUsername(username);
    const designerId = this.designerByUsername(username)?.id;
    this.notifications = this.notifications.filter(
      (n) =>
        !(
          n.id === id &&
          (n.account_id === account.id || n.account_id === designerId)
        ),
    );
  }

  // -- designer & earnings --------------------------------------------------

  enableDesigner(
    username: string,
    displayName: string,
    bio?: string,
  ): DesignerProfile {
    const account = this.accountByUsername(username);
    if (account.age_band === "13_17") {
      throw new MockApiError(
        "age_band",
        "Designer accounts are for people aged 18 and over",
        403,
      );
    }
    let designer = this.designerByUsername(username);
    if (!designer) {
      designer = {
        id: id("des"),
        account_id: account.id,
        username: account.username,
        display_name: displayName,
        bio: bio ?? "",
        avatar_url: account.avatar_url,
        payout_account: {
          provider_ref: null,
          bank_name: null,
          account_last4: null,
          kyc_state: "pending",
        },
        verified: false,
        location: account.profile_location,
        // Wire-shape placeholders only — every read derives the counts from
        // the follow graph / post list via projectDesigner, so enabling a
        // designer profile preserves the account's existing graph (the
        // 2026-07-22 live bug zeroed the header counts here).
        followers_count: 0,
        following_count: 0,
        posts_count: 0,
      };
      this.designers.push(designer);
    }
    account.designer.enabled = true;
    return this.projectDesigner(designer);
  }

  /**
   * Paystack account resolution (pages.md B8 scripted states): a 10-digit
   * number resolves to the holder's registered name; numbers starting "00"
   * reproduce the mismatch/unresolvable path deterministically.
   */
  resolveBank(
    username: string,
    bankCode: string,
    accountNumber: string,
  ): BankResolution {
    const account = this.accountByUsername(username);
    if (!bankCode) {
      throw new MockApiError("validation_failed", "Pick your bank", 422);
    }
    if (accountNumber === "1111111111") {
      throw new MockApiError(
        "bank_name_mismatch",
        "This account name doesn't match your verified name. Check the number and try again.",
        422,
      );
    }
    if (!/^\d{10}$/.test(accountNumber) || accountNumber.startsWith("00")) {
      throw new MockApiError(
        "bank_resolution_failed",
        "Could not resolve that account number",
        422,
      );
    }
    return {
      account_name: account.display_name.toUpperCase(),
      bank_code: bankCode,
      account_number: accountNumber,
    };
  }

  /**
   * GET /designer/banks: payouts follow the profile's own country and reach
   * Nigeria only today (the API's rule); anywhere else, or with no country,
   * there is no bank list to submit.
   */
  payoutBanks(username: string): PayoutBanks {
    const account = this.accountByUsername(username);
    if (!this.designerByUsername(username)) {
      throw new MockApiError(
        "designer_profile_required",
        "Enable a designer profile first",
        403,
      );
    }
    const country = (account.profile_location?.country ?? "").toUpperCase();
    const available = country === "NG";
    return {
      country,
      available,
      // How the API pays a designer there (model.PayoutBanks.route).
      route: available ? "paystack" : "none",
      items: available
        ? PAYOUT_BANKS.map(({ code, name }) => ({ code, name, country }))
        : [],
    };
  }

  attachPayoutAccount(
    username: string,
    bankCode: string,
    accountNumber: string,
  ): DesignerProfile["payout_account"] {
    const account = this.accountByUsername(username);
    if (account.age_band === "13_17") {
      throw new MockApiError(
        "age_band",
        "Payouts are for designers aged 18 and over",
        403,
      );
    }
    const designer = this.designerByUsername(username);
    if (!designer) {
      throw new MockApiError(
        "designer_profile_required",
        "Enable a designer profile first",
        403,
      );
    }
    // Same deterministic failure script as resolveBank.
    this.resolveBank(username, bankCode, accountNumber);
    // Designated fixture: 9999999999 attaches, then the provider invalidates
    // it — reproduces the KYC-lapse banner state (flows/designer.md §1).
    const lapsed = accountNumber === "9999999999";
    designer.payout_account = {
      provider_ref: `PSTK-RCP-${accountNumber.slice(-5)}`,
      bank_name: BANK_NAMES[bankCode] ?? bankCode,
      account_last4: accountNumber.slice(-4),
      kyc_state: lapsed ? "lapsed" : "verified",
    };
    account.designer.kyc_complete = !lapsed;
    return deepClone(designer.payout_account);
  }

  earnings(username: string): Earnings {
    const designer = this.designerByUsername(username);
    if (!designer) {
      throw new MockApiError(
        "designer_profile_required",
        "Earnings are available to designer profiles only",
        403,
      );
    }
    const transactions: EarningsEntry[] = [];
    let balance = 0;
    let pending = 0;
    let frozen = 0;
    for (const order of this.orders) {
      if (order.designer.id !== designer.id || !order.payment) continue;
      const net = order.payment.amount_cents - order.payment.platform_fee_cents;
      if (order.payment.state === "held") {
        const isFrozen = order.status === "disputed";
        if (isFrozen) frozen += net;
        else pending += net;
        const shipped = order.events.find((e) => e.kind === "shipped");
        transactions.push({
          id: `txn-held-${order.id}`,
          request_id: order.id,
          kind: isFrozen ? "escrow_frozen" : "escrow_held",
          label: isFrozen
            ? `${order.post.caption} · frozen while support decides`
            : `${order.post.caption} · held until delivery`,
          release_at:
            order.status === "shipped" && shipped
              ? new Date(
                  new Date(shipped.created_at).getTime() + AUTO_RELEASE_MS,
                ).toISOString()
              : null,
          amount_cents: net,
          currency: order.currency,
          order_number: `#${order.order_number}`,
          provider_ref: null,
          created_at:
            order.events.find((e) => e.kind === "paid")?.created_at ??
            order.created_at,
        });
      } else if (order.payment.state === "released") {
        balance += net;
        const deliveredAt =
          order.events.find((e) => e.kind === "delivered")?.created_at ??
          order.created_at;
        transactions.push({
          id: `txn-payout-${order.id}`,
          request_id: order.id,
          kind: "payout",
          label: designer.payout_account.bank_name
            ? `Payout to ${designer.payout_account.bank_name} ••${designer.payout_account.account_last4}`
            : `${order.post.caption} · released`,
          amount_cents: net,
          currency: order.currency,
          order_number: `#${order.order_number}`,
          provider_ref: `PSTK-TRF-${order.order_number}`,
          created_at: deliveredAt,
        });
        transactions.push({
          id: `txn-fee-${order.id}`,
          request_id: order.id,
          kind: "fee_line",
          label: "Apparule fee 10%",
          amount_cents: -order.payment.platform_fee_cents,
          currency: order.currency,
          order_number: `#${order.order_number}`,
          provider_ref: null,
          created_at: deliveredAt,
        });
      }
    }
    transactions.sort(
      (a, b) =>
        new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
    );
    return {
      balance_cents: balance,
      pending_cents: pending,
      frozen_cents: frozen,
      currency: "NGN",
      transactions,
    };
  }

  // -- trust & safety -------------------------------------------------------

  fileReport(
    reporterUsername: string,
    subjectKind: ReportSubjectKind,
    subjectId: string,
    reason: ReportReason,
    detail?: string,
  ): Report {
    const reporter = this.accountByUsername(reporterUsername);
    const reviewRow =
      subjectKind === "review"
        ? this.orderReviews.find((r) => r.id === subjectId && !r.hidden)
        : undefined;
    if (subjectKind === "review") {
      if (!reviewRow)
        throw new MockApiError("not_found", "Review not found", 404);
      if (reviewRow.reviewer.username === reporterUsername) {
        throw new MockApiError(
          "validation_failed",
          "You can't report your own content",
          422,
        );
      }
    }
    // One open row per subject: a second report joins it, and the same
    // account reporting again is the same report (api.md §5). A block's
    // staff row is its own and never takes a report in.
    const open = this.reports.find(
      (r) =>
        r.status === "open" &&
        r.reason !== "blocked" &&
        r.subject_kind === subjectKind &&
        r.subject_id === subjectId,
    );
    if (open) {
      if (open.reporter.id !== reporter.id) {
        open.report_count = (open.report_count ?? 1) + 1;
      }
      this.joinedReporters(open).add(reporter.id);
      return deepClone(open);
    }
    const post = this.posts.find((p) => p.id === subjectId);
    const comment = this.comments.find((c) => c.id === subjectId);
    const storyRow = this.stories.find((st) => st.id === subjectId);
    const commentPost = comment
      ? this.posts.find((p) => p.id === comment.post_id)
      : undefined;
    const report: Report = {
      id: id("rep"),
      reporter: { id: reporter.id, username: reporter.username },
      subject_kind: subjectKind,
      subject_id: subjectId,
      subject_preview: {
        text:
          reviewRow?.body ??
          post?.caption ??
          comment?.body ??
          storyRow?.text_overlay ??
          subjectId,
        thumb_url: post?.media[0]?.url ?? storyRow?.media.url ?? null,
        author_username:
          reviewRow?.reviewer.username ??
          post?.designer.username ??
          comment?.author.username ??
          storyRow?.author ??
          null,
        author_display_name: post?.designer.display_name ?? null,
        author_city: post?.designer.city ?? null,
        author_prior_actions: 0,
        subject_title:
          (post ?? commentPost)?.caption.split(/\s[—-]\s|\./)[0] ?? null,
        price_cents: post?.base_price_cents ?? null,
        currency: post?.currency ?? null,
      },
      reason,
      detail: detail ?? null,
      status: "open",
      report_count: 1,
      action: null,
      actioned_by: null,
      actioned_at: null,
      created_at: new Date().toISOString(),
    };
    const hold = this.chatHold(subjectKind, subjectId);
    if (hold) {
      report.preview = hold;
      report.subject_preview.text = hold.text;
      report.subject_preview.author_username = hold.author_username;
    }
    this.reports.unshift(report);
    return deepClone(report);
  }

  /**
   * The chat lines a message or conversation report holds, as the API's
   * evidence hold keeps them: ten lines either side of a reported message, or
   * a conversation's last twenty.
   */
  private chatHold(
    kind: ReportSubjectKind,
    subjectId: string,
  ): Report["preview"] | undefined {
    const now = Date.now();
    const live = (conv: string) =>
      this.chat.messages
        .filter(
          (m) =>
            m.conversation_id === conv && !m.deleted && m.visible_at <= now,
        )
        .sort((a, b) => a.created_at - b.created_at);
    const line = (
      m: (typeof this.chat.messages)[number],
      reported: boolean,
    ) => ({
      id: m.id,
      sender: m.sender,
      kind: m.kind,
      body: m.body,
      reported,
      created_at: new Date(m.created_at).toISOString(),
      shared_ref: m.shared_ref
        ? { type: m.shared_ref.type, id: m.shared_ref.id }
        : null,
    });
    if (kind === "message") {
      const anchor = this.chat.messages.find((m) => m.id === subjectId);
      if (!anchor) return undefined;
      const rows = live(anchor.conversation_id);
      const at = rows.findIndex((m) => m.id === subjectId);
      if (at < 0) return undefined;
      return {
        text: "Message held as evidence",
        author_username: anchor.sender,
        messages: rows
          .slice(Math.max(0, at - 10), at + 11)
          .map((m) => line(m, m.id === subjectId)),
      };
    }
    if (kind === "conversation") {
      const conv = this.chat.conversations.find((c) => c.id === subjectId);
      if (!conv) return undefined;
      return {
        text: `Conversation held as evidence (${conv.kind})`,
        author_username: null,
        conversation_kind: conv.kind,
        messages: live(conv.id)
          .filter((m) => m.kind !== "system")
          .slice(-20)
          .map((m) => line(m, false)),
      };
    }
    return undefined;
  }

  /**
   * POST/DELETE /blocks/{account}. A new block also files a `blocked` row in
   * the staff queue (Apple 1.2: who blocked whom, from which content), as the
   * API does; the blocked account is told nothing.
   */
  setBlock(
    blockerUsername: string,
    blockedUsername: string,
    on: boolean,
    from?: { from_kind?: string; from_id?: string } | null,
    known?: BlockRef,
  ): void {
    const blocker = this.accountByUsername(blockerUsername);
    const blocked = this.blockTarget(blockedUsername, known);
    if (blocker.id === blocked.id) {
      throw new MockApiError(
        "validation_failed",
        "You can't block yourself",
        422,
      );
    }
    const key = `${blocker.id}:${blocked.id}`;
    if (on) {
      const fresh = !this.blocks.has(key);
      this.blocks.add(key);
      if (!this.blockedAt.has(key)) {
        this.blockedAt.set(key, new Date().toISOString());
      }
      // A block drops follows both ways, as the API does.
      this.follows.delete(`${blocker.id}:${blocked.username}`);
      this.follows.delete(`${blocked.id}:${blocker.username}`);
      if (fresh) this.blockSignal(blocker, blocked, from);
    } else {
      this.blocks.delete(key);
      this.blockedAt.delete(key);
    }
  }

  /** An account, or a person another mock store seeds, to block by username. */
  private blockTarget(username: string, known?: BlockRef): BlockRef {
    const account = this.accounts.find((a) => a.username === username);
    if (account) return account;
    if (known) {
      this.blockRefs.set(username, known);
      return known;
    }
    const ref = this.blockRefs.get(username);
    return ref ?? this.accountByUsername(username);
  }

  private refByUsername(username: string): BlockRef | undefined {
    return (
      this.accounts.find((x) => x.username === username) ??
      this.blockRefs.get(username)
    );
  }

  /** Whether a block stands between the two accounts, either way. */
  blockedEither(aUsername: string, bUsername: string): boolean {
    const a = this.refByUsername(aUsername);
    const b = this.refByUsername(bUsername);
    if (!a || !b) return false;
    return (
      this.blocks.has(`${a.id}:${b.id}`) || this.blocks.has(`${b.id}:${a.id}`)
    );
  }

  private blockSignal(
    blocker: Account,
    blocked: BlockRef,
    from?: { from_kind?: string; from_id?: string } | null,
  ): void {
    const open = this.reports.some(
      (r) =>
        r.status === "open" &&
        r.reason === "blocked" &&
        r.reporter.id === blocker.id &&
        r.subject_id === blocked.id,
    );
    if (open) return;
    this.reports.unshift({
      id: id("rep"),
      reporter: { id: blocker.id, username: blocker.username },
      subject_kind: "account",
      subject_id: blocked.id,
      subject_preview: {
        text: blocked.username,
        thumb_url: null,
        author_username: blocked.username,
        author_display_name: blocked.display_name,
        author_prior_actions: 0,
      },
      reason: "blocked",
      detail: blockDetail(from, (kind, subject) => {
        switch (kind) {
          case "account":
            return subject === blocked.username || subject === blocked.id;
          case "post": {
            const look = this.posts.find((p) => p.id === subject);
            return look && look.designer.username === blocked.username;
          }
          case "comment": {
            const line = this.comments.find((c) => c.id === subject);
            return line && line.author.username === blocked.username;
          }
          case "story": {
            const story = this.stories.find((st) => st.id === subject);
            return story && story.author === blocked.username;
          }
        }
        return undefined;
      }),
      status: "open",
      report_count: 1,
      action: null,
      actioned_by: null,
      actioned_at: null,
      created_at: new Date().toISOString(),
    });
  }

  /** GET /blocks — the accounts [username] blocked, newest block first. */
  blockedBy(username: string): BlockedAccount[] {
    const blocker = this.accountByUsername(username);
    const rows: BlockedAccount[] = [];
    for (const key of this.blocks) {
      const [from, to] = key.split(":");
      if (from !== blocker.id) continue;
      const account =
        this.accounts.find((a) => a.id === to) ??
        [...this.blockRefs.values()].find((r) => r.id === to);
      if (!account) continue;
      rows.push({
        account: {
          id: account.id,
          username: account.username,
          display_name: account.display_name,
          avatar_url: account.avatar_url,
          is_designer: isAccount(account) ? account.designer.enabled : true,
          verified: false,
        },
        blocked_at: this.blockedAt.get(key) ?? new Date(0).toISOString(),
      });
    }
    return rows.sort((a, b) => b.blocked_at.localeCompare(a.blocked_at));
  }

  /** B7a is staff-only (pages.md) — non-staff read as forbidden. */
  private requireStaff(username: string): Account {
    const account = this.accountByUsername(username);
    if (!account.is_staff) {
      throw new MockApiError("forbidden", "Moderation is staff-only", 403);
    }
    return account;
  }

  /** The owner of a held post reads where its review stands. */
  reviewStatus(username: string, postId: string): ReviewStatus {
    const row = this.reviews.find((r) => r.review.post_id === postId);
    if (!row) throw new MockApiError("not_found", "Review not found", 404);
    if (row.owner !== username) {
      throw new MockApiError("forbidden", "Only the owner can see this", 403);
    }
    return deepClone(row.review);
  }

  /** The caller's own held items, as GET /me/under-review lists them. */
  underReviewItems(username: string): UnderReviewItem[] {
    return this.reviews
      .filter((r) => r.owner === username)
      .map((r) => ({
        id: r.review.post_id,
        kind: r.review.kind ?? "post",
        title: r.review.caption,
        posted_at: r.review.created_at,
        thumb_url: r.review.thumb_url,
        step: r.review.step,
        steps: r.review.steps,
      }));
  }

  /** One held item of the caller's; not_found for anyone else's. */
  underReviewItem(username: string, id: string): UnderReviewItem {
    const item = this.underReviewItems(username).find((i) => i.id === id);
    if (!item) throw new MockApiError("not_found", "Not found", 404);
    return item;
  }

  /** Staff: orders under dispute with the payment held on each. */
  /** Test and demo hook: the designer's posts stop taking requests, as after three strikes. */
  pauseDesigner(username: string): void {
    this.accountByUsername(username).designer.paused_at =
      new Date().toISOString();
  }

  /** Staff: designers whose posts are paused. */
  pausedDesigners(moderatorUsername: string): PausedDesigner[] {
    this.requireStaff(moderatorUsername);
    return this.accounts
      .filter((a) => a.designer.paused_at)
      .map((a) => ({
        username: a.username,
        display_name: a.display_name,
        paused_at: a.designer.paused_at as string,
        strikes: 3,
      }));
  }

  /** Staff: lift a designer's pause. */
  clearDesignerPause(moderatorUsername: string, username: string): void {
    this.requireStaff(moderatorUsername);
    const account = this.accountByUsername(username);
    if (!account.designer.paused_at) {
      throw new MockApiError("not_paused", "This designer is not paused", 409);
    }
    account.designer.paused_at = null;
  }

  disputedOrders(moderatorUsername: string): StaffDispute[] {
    this.requireStaff(moderatorUsername);
    return this.orders
      .filter((o) => o.status === "disputed")
      .map((o) => ({
        order_id: o.id,
        order_number: o.order_number,
        customer: o.customer.username,
        designer: o.designer.username,
        disputed_by:
          o.events.filter((e) => e.kind === "disputed").at(-1)?.actor ??
          "customer",
        reason: o.dispute?.reason ?? "other",
        detail: o.dispute?.detail ?? null,
        currency: o.currency,
        amount_cents: o.payment?.amount_cents ?? 0,
        fee_cents: o.payment?.platform_fee_cents ?? 0,
        payment_state: o.payment?.state ?? "",
        opened_at:
          o.events.filter((e) => e.kind === "disputed").at(-1)?.created_at ??
          o.created_at,
        post_caption: o.post.caption,
        post_thumb_url: o.post.thumb_url,
        order_status: o.status,
      }));
  }

  /**
   * Staff settle a dispute: release pays the designer, refunded gives the
   * shopper everything back, partial_refund gives back part and releases the
   * rest less the 10% fee on the rest.
   */
  resolveDispute(
    orderId: string,
    moderatorUsername: string,
    outcome: string,
    refundCents?: number,
  ) {
    this.requireStaff(moderatorUsername);
    const order = this.orders.find((o) => o.id === orderId);
    if (!order) throw new MockApiError("not_found", "Order not found", 404);
    if (order.status !== "disputed") {
      throw new MockApiError(
        "invalid_transition",
        "Only a disputed order can be resolved",
        409,
      );
    }
    if (!["delivered", "refunded", "partial_refund"].includes(outcome)) {
      throw new MockApiError(
        "validation_failed",
        "outcome must be delivered, refunded or partial_refund",
        422,
      );
    }
    if ((outcome === "partial_refund") !== (refundCents !== undefined)) {
      throw new MockApiError(
        "validation_failed",
        "refund_cents goes with partial_refund and nothing else",
        422,
      );
    }
    const payment = order.payment;
    if (outcome === "partial_refund") {
      if (
        !payment ||
        payment.state !== "held" ||
        !Number.isInteger(refundCents) ||
        refundCents! <= 0 ||
        refundCents! >= payment.amount_cents
      ) {
        throw new MockApiError(
          "validation_failed",
          "refund_cents must be more than 0 and less than the payment",
          422,
        );
      }
      const rest = payment.amount_cents - refundCents!;
      payment.refunded_cents = refundCents;
      payment.platform_fee_cents = Math.round(rest * 0.1);
      payment.state = "released";
      order.refund_cents = refundCents;
      this.transition(order, "delivered", "moderator");
    } else if (outcome === "delivered") {
      if (payment) payment.state = "released";
      this.transition(order, "delivered", "moderator");
    } else {
      if (payment) payment.state = "refunded";
      this.transition(order, "refunded", "moderator");
    }
    for (const to of [order.customer.id, order.designer.id]) {
      this.notify({
        account_id: to,
        kind: "status_change",
        payload_ref: order.id,
        text: `The dispute on order #${order.order_number} was resolved`,
        actor: { username: "support", avatar_url: null },
        thumb_url: order.post.thumb_url,
      });
    }
    return deepClone(order);
  }

  /** What staff read or wrote of an order under dispute, kept as the API keeps it. */
  staffReads: { staff: string; order_id: string; action: string }[] = [];

  private disputedOrderFor(orderId: string, moderatorUsername: string) {
    this.requireStaff(moderatorUsername);
    const order = this.orders.find((o) => o.id === orderId);
    if (!order || (order.status !== "disputed" && !order.dispute)) {
      throw new MockApiError("not_found", "Not found", 404);
    }
    return order;
  }

  /** Staff read an order that has or had a dispute, with its measurement snapshot. */
  staffOrder(orderId: string, moderatorUsername: string): CommissionRequest {
    const order = this.disputedOrderFor(orderId, moderatorUsername);
    this.staffReads.push({
      staff: moderatorUsername,
      order_id: orderId,
      action: "read_order",
    });
    return deepClone(order);
  }

  /** Staff read that order's thread, oldest first. */
  staffMessages(orderId: string, moderatorUsername: string): ThreadMessage[] {
    this.disputedOrderFor(orderId, moderatorUsername);
    this.staffReads.push({
      staff: moderatorUsername,
      order_id: orderId,
      action: "read_thread",
    });
    return deepClone(
      this.messages
        .filter((m) => m.request_id === orderId)
        .sort((a, b) => a.created_at.localeCompare(b.created_at)),
    );
  }

  /** Support writes into the thread of an order whose dispute is open. */
  staffPostMessage(
    orderId: string,
    moderatorUsername: string,
    body: string,
  ): ThreadMessage {
    const order = this.disputedOrderFor(orderId, moderatorUsername);
    const text = body.trim();
    if (text.length < 1 || text.length > 1000) {
      throw new MockApiError(
        "validation_failed",
        "Message body must be 1-1000 characters",
        422,
      );
    }
    if (order.status !== "disputed") {
      throw new MockApiError(
        "dispute_closed",
        "Support writes only into the thread of an order under dispute",
        409,
      );
    }
    const message: ThreadMessage = {
      id: id("msg"),
      request_id: orderId,
      author_id: "support",
      body: text,
      image_url: null,
      staff: true,
      created_at: new Date().toISOString(),
    };
    this.messages.push(message);
    for (const to of [order.customer.id, order.designer.id]) {
      this.notify({
        account_id: to,
        kind: "status_change",
        payload_ref: order.id,
        text: `Support wrote in the thread of order #${order.order_number}`,
        actor: { username: "support", avatar_url: null },
        thumb_url: order.post.thumb_url,
      });
    }
    this.staffReads.push({
      staff: moderatorUsername,
      order_id: orderId,
      action: "post_thread",
    });
    return deepClone(message);
  }

  moderationQueue(moderatorUsername: string): Report[] {
    this.requireStaff(moderatorUsername);
    // Open reports lead; the answered ones (actioned or dismissed) follow as
    // the audit trail, newest answer first (api.md §5).
    const answered = this.reports
      .filter((r) => r.status !== "open")
      .sort((a, b) => (b.actioned_at ?? "").localeCompare(a.actioned_at ?? ""));
    // model.Report always carries its source and the D86 review target.
    return deepClone(
      [...this.reports.filter((r) => r.status === "open"), ...answered].map(
        (r) => ({
          source: r.reporter ? "user" : "system",
          due_at: new Date(
            Date.parse(r.created_at) + 24 * 3_600_000,
          ).toISOString(),
          ...r,
        }),
      ),
    );
  }

  actOnReport(
    reportId: string,
    moderatorUsername: string,
    action: ModerationAction,
    input: ModerationActionInput = {},
  ): Report {
    const moderator = this.requireStaff(moderatorUsername);
    const report = this.reports.find((r) => r.id === reportId);
    if (!report) throw new MockApiError("not_found", "Report not found", 404);
    if (report.status !== "open") {
      throw new MockApiError("already_actioned", "Already actioned", 409);
    }
    const conversation = report.subject_kind === "conversation";
    const eff = effectiveKind(report.subject_kind, report.subject_id);
    if (!STAFF_ACTIONS[action]?.includes(eff)) {
      throw new MockApiError(
        "validation_failed",
        `that action does not apply to a ${eff} report`,
        422,
      );
    }
    const chat = conversation
      ? this.chat.conversations.find((c) => c.id === report.subject_id)
      : undefined;
    const held = new Set((report.preview?.messages ?? []).map((m) => m.id));
    const member = input.account
      ? chat?.members.find(
          (m) =>
            m.username === input.account ||
            `acc-${m.username}` === input.account,
        )
      : undefined;
    if (
      (conversation &&
        action === "remove_message" &&
        !input.message_ids?.length) ||
      (conversation &&
        ["restrict_messaging", "suspend_account", "remove_member"].includes(
          action,
        ) &&
        !input.account) ||
      // The API removes only lines the report's evidence hold keeps,
      // takes a member out of a group only, and acts on a member only.
      (conversation &&
        action === "remove_message" &&
        input.message_ids!.some((m) => !held.has(m))) ||
      (action === "remove_member" && chat?.kind !== "group") ||
      (conversation && input.account !== undefined && !member)
    ) {
      throw new MockApiError(
        "validation_failed",
        "that action does not apply to this report",
        422,
      );
    }
    if (action === "remove_message") {
      const ids = conversation ? input.message_ids! : [report.subject_id];
      for (const m of this.chat.messages) {
        if (!ids.includes(m.id)) continue;
        m.deleted = true;
        m.body = null;
        delete m.image_url;
        delete m.shared_ref;
      }
    }
    if (action === "restrict_messaging") report.action_days = input.days;
    if (action === "hide_review") this.hideReview(report.subject_id);
    if (action === "hide_post" && report.subject_kind === "post") {
      this.posts = this.posts.filter((p) => p.id !== report.subject_id);
    }
    if (action === "hide_post" && report.subject_kind === "comment") {
      const comment = this.comments.find((c) => c.id === report.subject_id);
      if (comment) comment.hidden_by_moderation = true;
    }
    report.status = action === "dismiss" ? "dismissed" : "actioned";
    report.action = action;
    report.actioned_by = { id: moderator.id, username: moderator.username };
    report.actioned_at = new Date().toISOString();
    // Report Sent promised to let the reporter know what staff decided; a
    // block's staff signal was never a report (flows/trust-safety.md §1).
    if (report.reason !== "blocked") {
      for (const reporterId of this.joinedReporters(report)) {
        this.notify({
          account_id: reporterId,
          kind: "report_update",
          payload_ref: report.id,
          text: reportDecisionText(
            report.subject_kind,
            action,
            report.subject_id,
          ),
          actor: null,
          thumb_url: null,
        });
      }
      this.reporters.delete(report.id);
    }
    return deepClone(report);
  }

  /** Every account whose report an open row stands for (its first included). */
  private joinedReporters(report: Report): Set<string> {
    let set = this.reporters.get(report.id);
    if (!set) {
      set = new Set([report.reporter.id]);
      this.reporters.set(report.id, set);
    }
    return set;
  }

  // -- media (composer uploads — stands in for object storage) --------------

  uploadMedia(
    data: string,
    contentType: string,
    meta: { kind?: string; owner?: string } = {},
  ): { id: string; url: string } {
    const mediaId = id("med");
    this.media.set(mediaId, { data, contentType, ...meta });
    return { id: mediaId, url: `/api/mock/v1/media/${mediaId}` };
  }

  getMedia(mediaId: string): { data: string; contentType: string } {
    const item = this.media.get(mediaId);
    if (!item) throw new MockApiError("not_found", "Media not found", 404);
    return item;
  }

  // -- consent ----------------------------------------------------------------

  consentFor(username: string) {
    return this.accountByUsername(username).consent.map((c) => ({
      granted: true,
      ...deepClone(c),
    }));
  }

  recordConsent(
    username: string,
    document: "tos" | "privacy",
    version: string,
  ) {
    const account = this.accountByUsername(username);
    // POST /consent is not a route a held account may call (router.parentOpen).
    if (
      account.age_band === "13_17" &&
      account.parent_consent?.state !== "approved"
    ) {
      throw new MockApiError(
        "forbidden",
        "Your parent or guardian needs to approve your account first",
        403,
        { reason: "parent_consent_pending" },
      );
    }
    const record = {
      document,
      version,
      accepted_at: new Date().toISOString(),
    };
    account.consent = [
      ...account.consent.filter((c) => c.document !== document),
      record,
    ];
    return deepClone(record);
  }
}

// Module singleton, dev-persistent across HMR reloads.
const globalKey = Symbol.for("apparule.mock-store");
type GlobalWithStore = typeof globalThis & { [globalKey]?: MockStore };

export function getStore(): MockStore {
  const g = globalThis as GlobalWithStore;
  if (!g[globalKey]) {
    g[globalKey] = new MockStore();
  }
  return g[globalKey];
}

/** Test hook: reset to the seeded state. */
export function resetStore(): MockStore {
  const g = globalThis as GlobalWithStore;
  clearRenames();
  clearBodyLooks();
  g[globalKey] = new MockStore();
  return g[globalKey];
}

// Re-exported so tests can assert against seed freshness helpers.
export { daysAgo };
