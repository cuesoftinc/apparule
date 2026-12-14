import { landingAsset } from "@/lib/landing-asset";
// The services of the Apparule stack, the one list the 3D map, its accessible list and its tests read.
// Roles are the words of docs/architecture.md and the service READMEs; `compose` names the docker-compose.yml service each node stands for.

import { N_ } from "@/i18n/marker";

export type GroupId = "clients" | "gateway" | "data" | "workers" | "outside";
export type LinkKind = "request" | "event" | "data";
export type ZoneId = "clients" | "cloud" | "providers";

/** One Apparule illustration per kind of component (public/landing/architecture/icons, made by scripts/generate-architecture-icons.mjs). */
export type IconKind =
  | "service"
  | "database"
  | "cache"
  | "stream"
  | "bucket"
  | "scheduler"
  | "mobile"
  | "browser"
  | "payments"
  | "email"
  | "push";

export function iconSrc(kind: IconKind, dark: boolean): string {
  return landingAsset(
    `/landing/architecture/icons/${kind}${dark ? "-dark" : ""}.svg`,
  );
}

export interface ArchGroup {
  id: GroupId;
  label: string;
  /** Column of the wide layout, left to right. */
  column: number;
}

export interface ArchNode {
  id: string;
  label: string;
  /** The illustration drawn on its tile. */
  icon: IconKind;
  /** What it is built with, shown under the label in the list. */
  tech: string;
  group: GroupId;
  /** One line, from the docs. */
  role: string;
  /** Row of the wide layout, top to bottom (a fractional row sits between two). */
  row: number;
  /** Order inside its band when the groups stack (phone and iPad); the row when absent. */
  band?: number;
  /** Order inside its band on a phone (two tiles a row), when it differs from `band`. */
  phone?: number;
  /** docker-compose.yml service names this node stands for. */
  compose?: readonly string[];
  /** A provider outside the stack: drawn faint. */
  external?: boolean;
}

export interface ArchLink {
  id: string;
  from: string;
  to: string;
  kind: LinkKind;
  /** Light runs both ways (a request out and its result back). */
  both?: boolean;
  /** One line for the list of links. */
  label: string;
}

export interface ArchZone {
  id: ZoneId;
  label: string;
  groups: readonly GroupId[];
  /** Drawn as a dashed boundary (what runs in the cloud); the others are solid boxes. */
  dashed: boolean;
}

export const ZONES: readonly ArchZone[] = [
  { id: "clients", label: N_("Clients"), groups: ["clients"], dashed: false },
  {
    id: "cloud",
    label: N_("Cloud"),
    groups: ["gateway", "data", "workers"],
    dashed: true,
  },
  {
    id: "providers",
    label: N_("Providers"),
    groups: ["outside"],
    dashed: false,
  },
];

export const GROUPS: readonly ArchGroup[] = [
  { id: "clients", label: N_("Clients"), column: 0 },
  { id: "gateway", label: N_("API and Gateway"), column: 1 },
  { id: "data", label: N_("Data and Events"), column: 2 },
  { id: "workers", label: N_("Workers"), column: 3 },
  { id: "outside", label: N_("Providers"), column: 4 },
];

export const NODES: readonly ArchNode[] = [
  {
    id: "flutter",
    label: "Flutter app",
    icon: "mobile",
    tech: "Dart",
    group: "clients",
    row: 1.25,
    phone: 0,
    role: N_("The app: guided two-pose capture, feed, orders."),
  },
  {
    id: "web",
    label: "Next.js web",
    icon: "browser",
    tech: "Next.js",
    group: "clients",
    row: 2.75,
    phone: 10,
    role: N_("Landing, docs hub and dashboard; proxies /api/v1."),
    compose: ["web"],
  },
  {
    id: "sweeps",
    label: N_("Sweeps"),
    icon: "scheduler",
    tech: "Go · cmd/jobs",
    group: "gateway",
    row: 0,
    band: 0,
    phone: 0,
    role: N_("Scheduled sweeps: captures, orders, reconcile and retention."),
    compose: ["jobs"],
  },
  {
    id: "common",
    label: "api/common",
    icon: "service",
    tech: "Go",
    group: "gateway",
    row: 1.25,
    band: 10,
    phone: 20,
    role: N_(
      "The whole product API: auth, social, orders; authorizes every upload and stores every decision.",
    ),
    compose: ["common"],
  },
  {
    id: "uploads",
    label: "api/uploads",
    icon: "service",
    tech: "NestJS",
    group: "gateway",
    row: 3.25,
    band: 20,
    phone: 30,
    role: N_(
      "Thin gateway: verifies tickets, checks and cleans images, hands off by pointer.",
    ),
    compose: ["uploads"],
  },
  {
    id: "realtime",
    label: "api/realtime",
    icon: "service",
    tech: "Node · WebSocket",
    group: "gateway",
    row: 4.5,
    band: 30,
    phone: 10,
    role: N_(
      "Socket gateway: a ticket opens one socket per app or tab, and Redis pings fan out to it.",
    ),
    compose: ["realtime"],
  },
  {
    id: "postgres",
    label: "Postgres",
    icon: "database",
    tech: "Database",
    group: "data",
    row: 0,
    band: 0,
    phone: 20,
    role: N_(
      "The system of record, read and written only by api/common, with row-level security.",
    ),
    compose: ["postgres"],
  },
  {
    id: "redis",
    label: "Redis",
    icon: "cache",
    tech: "Cache",
    group: "data",
    row: 1,
    band: 20,
    phone: 10,
    role: N_(
      "Holds the rate-limit windows and the ping channels api/realtime fans out.",
    ),
    compose: ["redis"],
  },
  {
    id: "kafka",
    label: "Kafka",
    icon: "stream",
    tech: "Event bus",
    group: "data",
    row: 2,
    band: 30,
    phone: 0,
    role: N_(
      "The shared bus: cuelabs.uploads, cuelabs.requests and cuelabs.results.",
    ),
    compose: ["kafka", "kafka-init"],
  },
  {
    id: "objects",
    label: N_("Object storage"),
    icon: "bucket",
    tech: "S3-compatible",
    group: "data",
    row: 3,
    band: 10,
    phone: 30,
    role: N_(
      "Holds the images: tmp, captures, media, attachments and exports.",
    ),
    compose: ["seaweedfs"],
  },
  {
    id: "commerce",
    label: "api/commerce",
    icon: "service",
    tech: "Python",
    group: "workers",
    row: 1,
    phone: 30,
    role: N_("Every money decision, plus push and email delivery."),
    compose: ["commerce"],
  },
  {
    id: "segmentation",
    label: "api/segmentation",
    icon: "service",
    tech: "Python · MediaPipe, Anny",
    group: "workers",
    row: 0,
    phone: 10,
    role: N_("Pose QC and body measurements from the two photos."),
    compose: ["segmentation"],
  },
  {
    id: "media",
    label: "api/media",
    icon: "service",
    tech: "Python",
    group: "workers",
    row: 2,
    phone: 0,
    role: N_("Video transcoding and live channels."),
    compose: ["media", "mediamtx", "liveprovider"],
  },
  {
    id: "moderation",
    label: "api/moderation",
    icon: "service",
    tech: "Python",
    group: "workers",
    row: 3,
    phone: 20,
    role: N_(
      "The upload gate: fashion and safety verdicts on images and video frames.",
    ),
    compose: ["moderation"],
  },
  {
    id: "paystack",
    label: "Paystack",
    icon: "payments",
    tech: "Payments",
    group: "outside",
    row: 0,
    phone: 10,
    role: N_(
      "Charges, transfers and refunds; signed webhooks reach api/common.",
    ),
    external: true,
    compose: ["paystack-emulator"],
  },
  {
    id: "stripe",
    label: "Stripe",
    icon: "payments",
    tech: "Payments",
    group: "outside",
    row: 1,
    phone: 20,
    role: N_("Payment provider for the currencies Paystack does not serve."),
    external: true,
    compose: ["stripe-emulator"],
  },
  {
    id: "brevo",
    label: "Brevo",
    icon: "email",
    tech: "Email",
    group: "outside",
    row: 2,
    phone: 0,
    role: N_("Delivers the money emails."),
    external: true,
  },
  {
    id: "fcm",
    label: "FCM",
    icon: "push",
    tech: "Push",
    group: "outside",
    row: 3,
    phone: 30,
    role: N_("Delivers push notifications."),
    external: true,
  },
];

export const LINKS: readonly ArchLink[] = [
  {
    id: "flutter-common",
    from: "flutter",
    to: "common",
    kind: "request",
    label: N_("REST calls"),
  },
  {
    id: "flutter-uploads",
    from: "flutter",
    to: "uploads",
    kind: "request",
    label: N_("Uploads with a ticket"),
  },
  {
    id: "web-common",
    from: "web",
    to: "common",
    kind: "request",
    label: N_("/api/v1 proxy"),
  },
  {
    id: "web-uploads",
    from: "web",
    to: "uploads",
    kind: "request",
    label: N_("Uploads through the proxy"),
  },
  {
    id: "flutter-realtime",
    from: "flutter",
    to: "realtime",
    kind: "request",
    label: N_("One socket per app, opened with a ticket"),
  },
  {
    id: "web-realtime",
    from: "web",
    to: "realtime",
    kind: "request",
    label: N_("One socket per tab, opened with a ticket"),
  },
  {
    id: "paystack-common",
    from: "paystack",
    to: "common",
    kind: "request",
    label: N_("Signed webhooks"),
  },
  {
    id: "sweeps-common",
    from: "sweeps",
    to: "common",
    kind: "request",
    label: N_("Scheduled sweeps"),
  },
  {
    id: "common-postgres",
    from: "common",
    to: "postgres",
    kind: "data",
    label: N_("Sole Postgres client"),
  },
  {
    id: "common-redis",
    from: "common",
    to: "redis",
    kind: "data",
    label: N_("Rate limits, publishes pings"),
  },
  {
    id: "common-objects",
    from: "common",
    to: "objects",
    kind: "data",
    label: N_("Moves confirmed images"),
  },
  {
    id: "common-kafka",
    from: "common",
    to: "kafka",
    kind: "event",
    both: true,
    label: N_("Outbox out, results in"),
  },
  {
    id: "realtime-redis",
    from: "realtime",
    to: "redis",
    kind: "event",
    label: N_("Subscribes to ping channels"),
  },
  {
    id: "uploads-kafka",
    from: "uploads",
    to: "kafka",
    kind: "event",
    label: N_("Pointers on cuelabs.uploads"),
  },
  {
    id: "uploads-objects",
    from: "uploads",
    to: "objects",
    kind: "data",
    label: N_("Cleaned images to tmp"),
  },
  {
    id: "uploads-moderation",
    from: "uploads",
    to: "moderation",
    kind: "request",
    label: N_("A verdict before anything is stored"),
  },
  {
    id: "kafka-segmentation",
    from: "kafka",
    to: "segmentation",
    kind: "event",
    both: true,
    label: N_("capture.ready in, capture.measured out"),
  },
  {
    id: "objects-segmentation",
    from: "objects",
    to: "segmentation",
    kind: "data",
    label: N_("Reads the tmp images"),
  },
  {
    id: "kafka-commerce",
    from: "kafka",
    to: "commerce",
    kind: "event",
    both: true,
    label: N_("Orders and provider events in, payments.outcome out"),
  },
  {
    id: "kafka-media",
    from: "kafka",
    to: "media",
    kind: "event",
    both: true,
    label: N_("Transcode and live requests in, results out"),
  },
  {
    id: "media-moderation",
    from: "media",
    to: "moderation",
    kind: "request",
    label: N_("Live frames for a verdict"),
  },
  {
    id: "media-objects",
    from: "media",
    to: "objects",
    kind: "data",
    label: N_("Writes the video ladder"),
  },
  {
    id: "commerce-paystack",
    from: "commerce",
    to: "paystack",
    kind: "request",
    label: N_("Transfers and refunds"),
  },
  {
    id: "commerce-stripe",
    from: "commerce",
    to: "stripe",
    kind: "request",
    label: N_("Payments"),
  },
  {
    id: "commerce-brevo",
    from: "commerce",
    to: "brevo",
    kind: "request",
    label: N_("Money emails"),
  },
  {
    id: "commerce-fcm",
    from: "commerce",
    to: "fcm",
    kind: "request",
    label: N_("Push"),
  },
];

export const LINK_KINDS: Record<LinkKind, string> = {
  request: N_("Request"),
  event: N_("Kafka event"),
  data: N_("Data"),
};

export function nodeById(id: string): ArchNode {
  const node = NODES.find((n) => n.id === id);
  if (!node) throw new Error(`Unknown node ${id}`);
  return node;
}

export function zoneOf(group: GroupId): ArchZone {
  const zone = ZONES.find((z) => z.groups.includes(group));
  if (!zone) throw new Error(`No zone for ${group}`);
  return zone;
}

export function groupOf(id: GroupId): ArchGroup {
  const group = GROUPS.find((g) => g.id === id);
  if (!group) throw new Error(`Unknown group ${id}`);
  return group;
}
