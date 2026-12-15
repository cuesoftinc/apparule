// Copy of the open-source edition's sections (ruling C75), from Figma file A, page Landing · apparule.com
// (frames Landing · Open Source, Desktop and Phone, Light and Dark). Chrome is Title Case, body sentence case.
import { N_, tNow } from "@/i18n/marker";
import type { IconName } from "./parts";

export const OPEN_SOURCE_NAV_LINKS = [
  { label: N_("Developers"), href: "#developers" },
  { label: N_("Self-Host"), href: "#self-host" },
  { label: N_("FAQ"), href: "#faq" },
  { label: N_("Community"), href: "#community" },
] as const;

export const OPEN_SOURCE_FOOTER_COLUMN = {
  heading: N_("Open Source"),
  links: [
    { label: N_("Developers"), href: "#developers" },
    { label: N_("Self-host"), href: "#self-host" },
    { label: N_("FAQ"), href: "#faq" },
    { label: N_("Community"), href: "#community" },
  ],
} as const;

export const DISCORD_URL = "https://discord.gg/CDfZxxrxbb";
export const GITBOOK_DEPLOYMENT_URL =
  "https://cuesoft.gitbook.io/apparule/system/deployment";
export const GITBOOK_ROADMAP_URL =
  "https://cuesoft.gitbook.io/apparule/product/roadmap";

export const DEVELOPERS = {
  eyebrow: N_("Developers"),
  title: N_("For Developers — Hack on the Interesting Parts"),
  subtitle: N_(
    "Flutter · Go · Node · Python CV · Next.js — MIT licensed, api/common + function-named services",
  ),
  topics: [
    {
      icon: "camera",
      title: N_("MediaPipe Pose QC"),
      body: N_(
        "Quality gates in Python that reject blur, tilt and partial bodies before they reach the model — 11 failure codes, each with its own retake guidance.",
      ),
    },
    {
      icon: "user",
      title: N_("Anny Body Modeling"),
      body: N_(
        "Fit a parametric body mesh from two views, then turn vertices into tape-measure girths. CV that ships to real tailors, not a paper demo.",
      ),
    },
    {
      icon: "card",
      title: N_("Escrow Order Lifecycle"),
      body: N_(
        "A Go order state machine with every money decision in Python: quotes, escrow holds, auto-refund deadlines, payouts on a balanced ledger. Every transition tested.",
      ),
    },
  ] satisfies readonly { icon: IconName; title: string; body: string }[],
} as const;

export const SELF_HOST = {
  eyebrow: N_("Self-Host"),
  title: N_("Self-Host — Own Your Data"),
  subtitle: N_(
    "Run Apparule for your atelier, your fashion school, or your city's designer community. One command brings up every service — API, CV pipeline, dashboard — on your own Postgres and S3-compatible storage. Your customers' measurements never leave your box.",
  ),
  tabs: [
    {
      label: "Docker Compose",
      code: "git clone https://github.com/cuesoftinc/apparule\ncd apparule && APPARULE_TRIAL=1 make selfhost-up",
    },
    {
      label: "Helm",
      code: "git clone https://github.com/cuesoftinc/apparule\ncd apparule && APPARULE_TRIAL=1 make helm-selfhost",
    },
  ],
  note: N_("All services, your storage, no lock-in."),
  ships: ["common", "uploads", "segmentation", "commerce", "web"],
  guide: N_("Read the Self-Host Guide →"),
} as const;

export const FAQ = {
  eyebrow: N_("FAQ"),
  title: N_("Frequently Asked"),
  items: [
    {
      id: "faq-1",
      question: N_("How accurate are camera measurements?"),
      answer: N_(
        "We target within ±0.8 in of a professional tape measure for most values. Good lighting and a full-body frame matter — the capture guide checks both, and you can correct any value manually.",
      ),
    },
    {
      id: "faq-2",
      question: N_("What happens to my photos?"),
      answer: N_(
        "Capture photos are used to compute your measurements, then auto-deleted within 30 days. The measurements live in your private vault — visible to no one, and shared only as a frozen snapshot inside a commission request you choose to send.",
      ),
    },
    {
      id: "faq-3",
      question: N_("How do payments and escrow work?"),
      answer: N_(
        "You pay when you accept a designer's quote, and the money is held in escrow — not sent ahead. Funds release to the designer when you confirm delivery; opening a dispute freezes payout until it's resolved. The platform fee is an itemized 10% of the quote.",
      ),
    },
    {
      id: "faq-4",
      question: N_("What do I need to self-host?"),
      answer: N_(
        "Docker and one command: docker compose up -d brings up everything that ships — common (Go), uploads (Node), segmentation and commerce (Python), and the web app — on your own Postgres, Kafka and S3-compatible storage. The self-host guide covers sizing and configuration.",
      ),
    },
    {
      id: "faq-5",
      question: N_("What license is Apparule under?"),
      answer: N_(
        "MIT. The whole product — mobile app, web, API, and the measurement pipeline — is open-source under the MIT license: fork it, self-host it, build on it.",
      ),
    },
  ],
} as const;

export const COMMUNITY = {
  eyebrow: N_("Open Source"),
  title: N_("Community"),
  card: {
    title: N_("Join the apparule Discord"),
    line: N_("Fit checks & dev chat, daily"),
    join: N_("Join"),
  },
  roadmap: N_("Roadmap →"),
  note: N_("An open-source product by CueLABS™"),
} as const;

/** The card's line: the live count in front of the neutral line, or the neutral line alone. */
export function communityLine(memberCount: number | null): string {
  return memberCount === null
    ? COMMUNITY.card.line
    : `${tNow("{count} members", { count: new Intl.NumberFormat("en-US").format(memberCount) })} · ${tNow(COMMUNITY.card.line)}`;
}

export const FINAL_CALL = {
  title: N_("Get Measured Once. Dress Like It Was Always Made for You."),
  cloud: N_("Try Cloud"),
  selfHost: N_("Self Host"),
  note: N_("Open-source · MIT licensed · Self-host in one line"),
} as const;
