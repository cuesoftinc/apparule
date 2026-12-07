// The services of the Apparule stack, the one list the 3D map, its accessible list and its tests read.
// Roles are the words of docs/architecture.md and the service READMEs; `compose` names the docker-compose.yml service each node stands for.

export type GroupId = "clients" | "gateway" | "data" | "workers" | "outside";
export type LinkKind = "request" | "event" | "data";

export interface ArchGroup {
  id: GroupId;
  label: string;
  /** Column of the wide layout, left to right. */
  column: number;
}

export interface ArchNode {
  id: string;
  label: string;
  /** What it is built with, shown under the label in the list. */
  tech: string;
  group: GroupId;
  /** One line, from the docs. */
  role: string;
  /** Row of the wide layout (a fractional row sits between two). */
  row: number;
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

export const GROUPS: readonly ArchGroup[] = [
  { id: "clients", label: "Clients", column: 0 },
  { id: "gateway", label: "API and Gateway", column: 1 },
  { id: "data", label: "Data and Events", column: 2 },
  { id: "workers", label: "Workers", column: 3 },
  { id: "outside", label: "Providers", column: 4 },
];

export const NODES: readonly ArchNode[] = [
  {
    id: "flutter",
    label: "Flutter app",
    tech: "Dart",
    group: "clients",
    row: 1.5,
    role: "The app: guided two-pose capture, feed, orders.",
  },
  {
    id: "web",
    label: "Next.js web",
    tech: "Next.js",
    group: "clients",
    row: 3.5,
    role: "Landing, docs hub and dashboard; proxies /api/v1.",
    compose: ["web"],
  },
  {
    id: "sweeps",
    label: "Sweeps",
    tech: "Go · cmd/jobs",
    group: "gateway",
    row: 0.5,
    role: "Scheduled sweeps: captures, orders, reconcile and retention.",
    compose: ["jobs"],
  },
  {
    id: "common",
    label: "api/common",
    tech: "Go",
    group: "gateway",
    row: 2.5,
    role: "The whole product API: auth, social, orders; authorizes every upload and stores every decision.",
    compose: ["common"],
  },
  {
    id: "uploads",
    label: "api/uploads",
    tech: "NestJS",
    group: "gateway",
    row: 4.5,
    role: "Thin gateway: verifies tickets, checks and cleans images, hands off by pointer.",
    compose: ["uploads"],
  },
  {
    id: "postgres",
    label: "Postgres",
    tech: "Database",
    group: "data",
    row: 0,
    role: "The system of record, read and written only by api/common, with row-level security.",
    compose: ["postgres"],
  },
  {
    id: "redis",
    label: "Redis",
    tech: "Cache",
    group: "data",
    row: 1.5,
    role: "Holds the rate-limit windows.",
    compose: ["redis"],
  },
  {
    id: "kafka",
    label: "Kafka",
    tech: "Event bus",
    group: "data",
    row: 3,
    role: "The shared bus: cuelabs.uploads, cuelabs.requests and cuelabs.results.",
    compose: ["kafka", "kafka-init"],
  },
  {
    id: "objects",
    label: "Object storage",
    tech: "S3-compatible",
    group: "data",
    row: 4.5,
    role: "Holds the images: tmp, captures, media, attachments and exports.",
    compose: ["seaweedfs"],
  },
  {
    id: "commerce",
    label: "api/commerce",
    tech: "Python",
    group: "workers",
    row: 1.5,
    role: "Every money decision, plus push and email delivery.",
    compose: ["commerce"],
  },
  {
    id: "segmentation",
    label: "api/segmentation",
    tech: "Python · MediaPipe, Anny",
    group: "workers",
    row: 3,
    role: "Pose QC and body measurements from the two photos.",
    compose: ["segmentation"],
  },
  {
    id: "media",
    label: "api/media",
    tech: "Python",
    group: "workers",
    row: 4.5,
    role: "Video transcoding and live channels.",
    compose: ["media", "mediamtx", "liveprovider"],
  },
  {
    id: "moderation",
    label: "api/moderation",
    tech: "Python",
    group: "workers",
    row: 6,
    role: "The upload gate: fashion and safety verdicts on images and video frames.",
    compose: ["moderation"],
  },
  {
    id: "paystack",
    label: "Paystack",
    tech: "Payments",
    group: "outside",
    row: 0,
    role: "Charges, transfers and refunds; signed webhooks reach api/common.",
    external: true,
    compose: ["paystack-emulator"],
  },
  {
    id: "stripe",
    label: "Stripe",
    tech: "Payments",
    group: "outside",
    row: 1.2,
    role: "Payment provider for the currencies Paystack does not serve.",
    external: true,
    compose: ["stripe-emulator"],
  },
  {
    id: "brevo",
    label: "Brevo",
    tech: "Email",
    group: "outside",
    row: 2.4,
    role: "Delivers the money emails.",
    external: true,
  },
  {
    id: "fcm",
    label: "FCM",
    tech: "Push",
    group: "outside",
    row: 3.6,
    role: "Delivers push notifications.",
    external: true,
  },
];

export const LINKS: readonly ArchLink[] = [
  {
    id: "flutter-common",
    from: "flutter",
    to: "common",
    kind: "request",
    label: "REST calls",
  },
  {
    id: "flutter-uploads",
    from: "flutter",
    to: "uploads",
    kind: "request",
    label: "Uploads with a ticket",
  },
  {
    id: "web-common",
    from: "web",
    to: "common",
    kind: "request",
    label: "/api/v1 proxy",
  },
  {
    id: "web-uploads",
    from: "web",
    to: "uploads",
    kind: "request",
    label: "Uploads through the proxy",
  },
  {
    id: "paystack-common",
    from: "paystack",
    to: "common",
    kind: "request",
    label: "Signed webhooks",
  },
  {
    id: "sweeps-common",
    from: "sweeps",
    to: "common",
    kind: "request",
    label: "Scheduled sweeps",
  },
  {
    id: "common-postgres",
    from: "common",
    to: "postgres",
    kind: "data",
    label: "Sole Postgres client",
  },
  {
    id: "common-redis",
    from: "common",
    to: "redis",
    kind: "data",
    label: "Rate limits",
  },
  {
    id: "common-objects",
    from: "common",
    to: "objects",
    kind: "data",
    label: "Moves confirmed images",
  },
  {
    id: "common-kafka",
    from: "common",
    to: "kafka",
    kind: "event",
    both: true,
    label: "Outbox out, results in",
  },
  {
    id: "uploads-kafka",
    from: "uploads",
    to: "kafka",
    kind: "event",
    label: "Pointers on cuelabs.uploads",
  },
  {
    id: "uploads-objects",
    from: "uploads",
    to: "objects",
    kind: "data",
    label: "Cleaned images to tmp",
  },
  {
    id: "uploads-moderation",
    from: "uploads",
    to: "moderation",
    kind: "request",
    label: "A verdict before anything is stored",
  },
  {
    id: "kafka-segmentation",
    from: "kafka",
    to: "segmentation",
    kind: "event",
    both: true,
    label: "capture.ready in, capture.measured out",
  },
  {
    id: "objects-segmentation",
    from: "objects",
    to: "segmentation",
    kind: "data",
    label: "Reads the tmp images",
  },
  {
    id: "kafka-commerce",
    from: "kafka",
    to: "commerce",
    kind: "event",
    both: true,
    label: "Orders and provider events in, payments.outcome out",
  },
  {
    id: "kafka-media",
    from: "kafka",
    to: "media",
    kind: "event",
    both: true,
    label: "Transcode and live requests in, results out",
  },
  {
    id: "media-moderation",
    from: "media",
    to: "moderation",
    kind: "request",
    label: "Live frames for a verdict",
  },
  {
    id: "media-objects",
    from: "media",
    to: "objects",
    kind: "data",
    label: "Writes the video ladder",
  },
  {
    id: "commerce-paystack",
    from: "commerce",
    to: "paystack",
    kind: "request",
    label: "Transfers and refunds",
  },
  {
    id: "commerce-stripe",
    from: "commerce",
    to: "stripe",
    kind: "request",
    label: "Payments",
  },
  {
    id: "commerce-brevo",
    from: "commerce",
    to: "brevo",
    kind: "request",
    label: "Money emails",
  },
  {
    id: "commerce-fcm",
    from: "commerce",
    to: "fcm",
    kind: "request",
    label: "Push",
  },
];

export const LINK_KINDS: Record<LinkKind, string> = {
  request: "Request",
  event: "Kafka event",
  data: "Data",
};

export function nodeById(id: string): ArchNode {
  const node = NODES.find((n) => n.id === id);
  if (!node) throw new Error(`Unknown node ${id}`);
  return node;
}

export function groupOf(id: GroupId): ArchGroup {
  const group = GROUPS.find((g) => g.id === id);
  if (!group) throw new Error(`Unknown group ${id}`);
  return group;
}
