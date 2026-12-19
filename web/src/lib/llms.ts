// The text of /llms.txt for this deployment: a grounding document for language models, in the landing's own words.
import {
  FOOTER,
  HERO,
  SECTION_COPY,
} from "@/components/landing/landing-content";
import {
  COMMUNITY,
  DEVELOPERS,
  DISCORD_URL,
  FAQ,
  GITBOOK_DEPLOYMENT_URL,
  GITBOOK_ROADMAP_URL,
  SELF_HOST,
} from "@/components/landing/open-source-content";
import {
  CUELABS_URL,
  CUESOFT_URL,
  REPOSITORY_URL,
  SITE_DESCRIPTION,
  SITE_NAME,
} from "@/data/seo";
import { STORE_URLS } from "@/components/landing/StoreBadge";
import { isOpenSourceEdition } from "@/lib/edition";
import { absoluteUrl, siteUrl } from "@/lib/site";
import {
  CHILD_SAFETY_PATH,
  DELETE_ACCOUNT_PATH,
  PRIVACY_PATH,
  HELP_CENTRE_URL,
  SUPPORT_EMAIL,
  SUPPORT_PATH,
} from "@/lib/support";

const STANDARD_URL = "https://github.com/cuesoftinc/oss-engineering-standards";
const CLIENTS_URL = "https://clients.cuesoft.io";
const CUELABS_EMAIL = "cuelabs@cuesoft.io";

type Entry = readonly [label: string, url: string, summary: string];

const list = (entries: readonly Entry[]) =>
  entries.map(([label, url, summary]) => `- [${label}](${url}): ${summary}`);

const lowerFirst = (text: string) =>
  text.charAt(0).toLowerCase() + text.slice(1);

const section = (heading: string, lines: readonly string[]) =>
  [`## ${heading}`, "", ...lines, ""].join("\n");

// The apps on their stores, each once it has a listing (the commercial edition only; the open-source edition self-hosts).
function storeLinks(): Entry[] {
  const stores: Entry[] = [];
  if (STORE_URLS.appStore)
    stores.push([
      "App Store",
      STORE_URLS.appStore,
      "Apparule for iPhone and iPad",
    ]);
  if (STORE_URLS.googlePlay)
    stores.push(["Google Play", STORE_URLS.googlePlay, "Apparule for Android"]);
  return stores;
}

function pages(): Entry[] {
  const common: Entry[] = [
    ["Home", absoluteUrl("/"), `${HERO.eyebrow}: ${HERO.headline}`],
    [
      "Shop the Feed",
      absoluteUrl("/#marketplace"),
      SECTION_COPY.marketplace.title,
    ],
    ["How It Works", absoluteUrl("/#how-it-works"), SECTION_COPY.how.title],
    ["Scenes", absoluteUrl("/#scenes"), SECTION_COPY.scenes.title],
    ["For Designers", absoluteUrl("/#designers"), SECTION_COPY.designers.title],
    ["Trust", absoluteUrl("/#trust"), SECTION_COPY.trust.title],
    ["Get the App", absoluteUrl("/#get-the-app"), SECTION_COPY.getTheApp.title],
  ];
  const openSource: Entry[] = isOpenSourceEdition()
    ? [
        [
          DEVELOPERS.eyebrow,
          absoluteUrl("/#developers"),
          DEVELOPERS.topics.map((topic) => topic.title).join(", "),
        ],
        [
          SELF_HOST.eyebrow,
          absoluteUrl("/#self-host"),
          `run every service on your own storage with ${SELF_HOST.tabs
            .map((tab) => tab.label)
            .join(" or ")}`,
        ],
        [
          COMMUNITY.title,
          absoluteUrl("/#community"),
          `${COMMUNITY.card.title}: ${lowerFirst(COMMUNITY.card.line)}`,
        ],
        [
          FAQ.eyebrow,
          absoluteUrl("/#faq"),
          "measurement accuracy, photos, payments and escrow, self-hosting and the licence",
        ],
      ]
    : [];
  const rest: Entry[] = [
    [
      "Sign In",
      absoluteUrl("/signin"),
      "with Google, Apple or an emailed code",
    ],
    [
      "API Reference",
      absoluteUrl("/docs/api"),
      "every endpoint, schema and error envelope of the Apparule API",
    ],
    [
      "Support",
      absoluteUrl(SUPPORT_PATH),
      "email and phone for help with an account, an order or the app",
    ],
    [
      "Delete Your Account",
      absoluteUrl(DELETE_ACCOUNT_PATH),
      "how to delete an account and its data, and what is kept",
    ],
    [
      "Privacy",
      absoluteUrl(PRIVACY_PATH),
      "what Apparule collects, who sees your measurements, how long photos are kept and how to use your rights",
    ],
    [
      "Child Safety Standards",
      absoluteUrl(CHILD_SAFETY_PATH),
      "the standards against child sexual abuse and exploitation, how to report and the child safety contact",
    ],
  ];
  return [...common, ...openSource, ...rest];
}

function openSourceLinks(): Entry[] {
  return [
    [
      `${SITE_NAME} on GitHub`,
      REPOSITORY_URL,
      "the open-source code, MIT licensed",
    ],
    [
      "Self-Host Guide",
      GITBOOK_DEPLOYMENT_URL,
      "deploying every service on your own cloud",
    ],
    ["Roadmap", GITBOOK_ROADMAP_URL, "where the product is heading"],
    ["Discord", DISCORD_URL, "fit checks and dev chat, daily"],
    [
      "Open-source engineering standard",
      STANDARD_URL,
      "the one standard every CueLABS(TM) repository follows",
    ],
  ];
}

function legalLinks(): Entry[] {
  const legal = FOOTER.columns.find((column) => column.heading === "Legal");
  const privacy = legal?.links.find((link) => link.label === "Privacy policy");
  const terms = legal?.links.find((link) => link.label === "Terms of use");
  if (!privacy || !terms)
    throw new Error("llms.txt: the footer's legal links moved");
  return [
    ["Privacy Notice", privacy.href, "the Apparule privacy notice"],
    ["Terms of Use", terms.href, "the Apparule terms of use"],
  ];
}

const ESTATE: readonly Entry[] = [
  ["Cuesoft", CUESOFT_URL, "the company"],
  ["CueTA(TM)", "https://cueta.cuesoft.io", "the talent academy"],
  ["CueLABS(TM)", CUELABS_URL, "open-source internships"],
  [
    "CueHIRE(TM)",
    "https://cuehire.cuesoft.io",
    "Cuesoft's talent and project management agency",
  ],
  [
    "Cueprise(TM)",
    "https://cueprise.cuesoft.io",
    "business management software on the client's own cloud",
  ],
  [
    "Storefront(TM)",
    "https://storefront.cuesoft.io",
    "e-commerce, booking and landing page sites, built free",
  ],
  [
    "Cuelearn(TM)",
    "https://cuelearn.cuesoft.io",
    "AI-powered learning for institutions",
  ],
  ["Clients", CLIENTS_URL, "client case studies"],
  ["The CueShow(TM)", "https://cueshow.cuesoft.io", "the Cuesoft podcast"],
  ["The CueBlog(TM)", "https://blog.cuesoft.io", "the Cuesoft blog"],
];

export function llmsTxt(): string {
  const openSource = isOpenSourceEdition();
  const summary = [
    `# ${SITE_NAME}`,
    "",
    `> ${HERO.headline}`,
    "",
    `${SITE_NAME} is the fashion social app. ${SITE_DESCRIPTION} ${SECTION_COPY.how.subtitle}`,
    "",
    ...(openSource
      ? [
          `${SITE_NAME} is an open-source product by CueLABS(TM), MIT licensed: fork it, self-host it, build on it.`,
          "",
        ]
      : [`${SITE_NAME} is a product of Cuesoft Inc.`, ""]),
  ];

  const about = [
    section(`About ${openSource ? "CueLABS(TM) and " : ""}Cuesoft`, [
      ...(openSource
        ? [
            "CueLABS(TM) is Cuesoft's open-source division. It proves engineers in public on open-source products, with maintainers reviewing every pull request.",
            "",
          ]
        : []),
      "Cuesoft is an AI company that builds its own engineers. It has been building",
      "software since 2017, and is incorporated as Cuesoft Inc. It works with clients worldwide.",
      "",
      "Three divisions, in sequence: CueTA(TM) trains engineers on live AI work,",
      "CueLABS(TM) proves them in public on open-source products, and CueHIRE(TM),",
      "Cuesoft's talent and project management agency, delivers them to companies",
      "through end-to-end delivery, managed engineers and referral hiring. Three",
      "products: Cueprise(TM), a business management system licensed per business and",
      "deployed on the client's own cloud, Storefront(TM), the website a business",
      "puts in front of its customers, and Cuelearn(TM), the learning platform Cuesoft",
      "sells to institutions.",
    ]),
  ];

  return [
    ...summary,
    section("Pages", list(pages())),
    ...(!openSource && storeLinks().length
      ? [section("Get the App", list(storeLinks()))]
      : []),
    ...(openSource ? [section("Open Source", list(openSourceLinks()))] : []),
    section(
      "Help",
      list([["Help Centre", HELP_CENTRE_URL, "the Apparule documentation"]]),
    ),
    section("Legal", list(legalLinks())),
    ...about,
    section("Contact", [
      `- Support: ${absoluteUrl(SUPPORT_PATH)}, ${SUPPORT_EMAIL}`,
      ...(openSource ? [`- Contributors: ${CUELABS_EMAIL}`] : []),
    ]),
    section("The Rest of the Estate", list(ESTATE)),
    section("Terms", [
      "Attribution is expected when this content is quoted or summarised. Please cite",
      "the page you took it from.",
    ]),
    `Source: ${siteUrl()}`,
    "",
  ].join("\n");
}
