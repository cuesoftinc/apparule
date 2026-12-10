// Copy of the open-source edition's sections (ruling C75), from Figma file A, page Landing · apparule.com
// (frames Landing · Open Source, Desktop and Phone, Light and Dark). Chrome is Title Case, body sentence case.
import type { IconName } from "./parts";

export const OPEN_SOURCE_NAV_LINKS = [
  { label: "Self-Host", href: "#self-host" },
  { label: "Developers", href: "#developers" },
  { label: "Community", href: "#community" },
  { label: "FAQ", href: "#faq" },
] as const;

export const OPEN_SOURCE_FOOTER_COLUMN = {
  heading: "Open Source",
  links: [
    { label: "Self-host", href: "#self-host" },
    { label: "Developers", href: "#developers" },
    { label: "Community", href: "#community" },
    { label: "FAQ", href: "#faq" },
  ],
} as const;

export const DISCORD_URL = "https://discord.gg/CDfZxxrxbb";
export const GITBOOK_DEPLOYMENT_URL =
  "https://cuesoft.gitbook.io/apparule/system/deployment";
export const GITBOOK_ROADMAP_URL =
  "https://cuesoft.gitbook.io/apparule/product/roadmap";

export const DEVELOPERS = {
  eyebrow: "Developers",
  title: "For Developers — Hack on the Interesting Parts",
  subtitle:
    "Flutter · Go · Node · Python CV · Next.js — MIT licensed, api/common + function-named services",
  topics: [
    {
      icon: "camera",
      title: "MediaPipe Pose QC",
      body: "Quality gates in Python that reject blur, tilt and partial bodies before they reach the model — 11 failure codes, each with its own retake guidance.",
    },
    {
      icon: "user",
      title: "Anny Body Modeling",
      body: "Fit a parametric body mesh from two views, then turn vertices into tape-measure girths. CV that ships to real tailors, not a paper demo.",
    },
    {
      icon: "card",
      title: "Escrow Order Lifecycle",
      body: "A Go order state machine with every money decision in Python: quotes, escrow holds, auto-refund deadlines, payouts on a balanced ledger. Every transition tested.",
    },
  ] satisfies readonly { icon: IconName; title: string; body: string }[],
} as const;

export const SELF_HOST = {
  eyebrow: "Self-Host",
  title: "Self-Host — Own Your Data",
  subtitle:
    "Run Apparule for your atelier, your fashion school, or your city's designer community. One command brings up every service — API, CV pipeline, dashboard — on your own Postgres and S3-compatible storage. Your customers' measurements never leave your box.",
  tabs: [
    {
      label: "Docker Compose",
      code: "git clone https://github.com/cuesoftinc/apparule\ncd apparule && docker compose up --build -d",
    },
    {
      label: "Helm",
      code: "git clone https://github.com/cuesoftinc/apparule\ncd apparule && helm install apparule deploy/helm",
    },
  ],
  note: "All services, your storage, no lock-in.",
  ships: ["common", "uploads", "segmentation", "commerce", "web"],
  guide: "Read the Self-Host Guide →",
} as const;

export const FAQ = {
  eyebrow: "FAQ",
  title: "Frequently Asked",
  items: [
    {
      id: "faq-1",
      question: "How accurate are camera measurements?",
      answer:
        "We target within ±0.8 in of a professional tape measure for most values. Good lighting and a full-body frame matter — the capture guide checks both, and you can correct any value manually.",
    },
    {
      id: "faq-2",
      question: "What happens to my photos?",
      answer:
        "Capture photos are used to compute your measurements, then auto-deleted within 30 days. The measurements live in your private vault — visible to no one, and shared only as a frozen snapshot inside a commission request you choose to send.",
    },
    {
      id: "faq-3",
      question: "How do payments and escrow work?",
      answer:
        "You pay when you accept a designer's quote, and the money is held in escrow — not sent ahead. Funds release to the designer when you confirm delivery; opening a dispute freezes payout until it's resolved. The platform fee is an itemized 10% of the quote.",
    },
    {
      id: "faq-4",
      question: "What do I need to self-host?",
      answer:
        "Docker and one command: docker compose up -d brings up everything that ships — common (Go), uploads (Node), segmentation and commerce (Python), and the web app — on your own Postgres, Kafka and S3-compatible storage. The self-host guide covers sizing and configuration.",
    },
    {
      id: "faq-5",
      question: "What license is Apparule under?",
      answer:
        "MIT. The whole product — mobile app, web, API, and the measurement pipeline — is open-source under the MIT license: fork it, self-host it, build on it.",
    },
  ],
} as const;

export const COMMUNITY = {
  eyebrow: "Open Source",
  title: "Community",
  card: {
    title: "Join the apparule Discord",
    line: "Fit checks & dev chat, daily",
    join: "Join",
  },
  roadmap: "Roadmap →",
  note: "An open-source product by CueLABS™",
} as const;

/** The card's line: the live count in front of the neutral line, or the neutral line alone. */
export function communityLine(memberCount: number | null): string {
  return memberCount === null
    ? COMMUNITY.card.line
    : `${new Intl.NumberFormat("en-US").format(memberCount)} members · ${COMMUNITY.card.line}`;
}

export const FINAL_CALL = {
  title: "Get Measured Once. Dress Like It Was Always Made for You.",
  cloud: "Try Cloud",
  selfHost: "Self Host",
  note: "Open-source · MIT licensed · Self-host in one line",
} as const;
