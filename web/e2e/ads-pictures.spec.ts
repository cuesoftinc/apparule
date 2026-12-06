// Pictures of the ads console for the Figma comparison (not a regression
// test; skipped unless ADS_PICTURES is set). One picture per screen, theme
// and width, headless, at most 1400 px, clipped, never fullPage.
import { mkdirSync } from "node:fs";
import { test, type Page, type Route } from "@playwright/test";

const OUT = process.env.ADS_PICTURES ?? "";
const WIDTHS = [
  { w: 1440, h: 900 },
  { w: 1024, h: 768 },
  { w: 390, h: 844 },
];
const THEMES = ["Light", "Dark"] as const;

test.skip(!OUT, "set ADS_PICTURES to the output folder");
test.describe.configure({ mode: "default" });

interface Ctx {
  page: Page;
  draft: Record<string, unknown>;
}

const hang = (page: Page, pattern: string) =>
  page.route(pattern, () => new Promise<void>(() => undefined));
const abort = (page: Page, pattern: string) =>
  page.route(pattern, (r: Route) => r.abort());
const fail = (page: Page, pattern: string, status = 500) =>
  page.route(pattern, (r: Route) =>
    r.fulfill({
      status,
      json: { error: { code: "internal", message: "x" } },
    }),
  );
const patchJson = (
  page: Page,
  pattern: string,
  change: (body: Record<string, unknown>) => Record<string, unknown>,
) =>
  page.route(pattern, async (route: Route) => {
    const res = await route.fetch();
    await route.fulfill({ response: res, json: change(await res.json()) });
  });

interface Shot {
  nn: string;
  name: string;
  route: string;
  actor?: string;
  draft?: boolean;
  setup?: (c: Ctx) => Promise<void>;
  after?: (c: Ctx) => Promise<void>;
}

const CAMPAIGN = "**/api/mock/v1/ads/campaigns/camp-ankara-suit";
const rejected = (b: Record<string, unknown>) => ({
  ...b,
  status: "rejected",
  paid: false,
  creative: {
    ...(b.creative as object),
    review_state: "rejected",
    rejection_reason: "not_fashion",
  },
});
const asoPay = (b: Record<string, unknown>) => ({
  ...b,
  status: "approved",
  paid: false,
  starts_at: new Date(Date.now() + 4 * 86_400_000).toISOString(),
  ends_at: new Date(Date.now() + 11 * 86_400_000).toISOString(),
});
const budgetUsed = (b: Record<string, unknown>) => ({
  ...b,
  status: "budget_used",
  spent_minor: b.budget_minor,
  remaining_minor: 0,
});

const SHOTS: Shot[] = [
  { nn: "01", name: "Ads Manager", route: "/dashboard/ads" },
  {
    nn: "02",
    name: "Ads Manager · Loading",
    route: "/dashboard/ads",
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/campaigns"),
  },
  {
    nn: "03",
    name: "Ads Manager · Empty",
    route: "/dashboard/ads",
    actor: "tunde.o",
  },
  {
    nn: "04",
    name: "Ads Manager · Error",
    route: "/dashboard/ads",
    setup: async ({ page }) => abort(page, "**/api/mock/v1/ads/campaigns"),
  },
  {
    nn: "05",
    name: "Ads Manager · No Access",
    route: "/dashboard/ads",
    actor: "kiki.adeyemi",
  },
  { nn: "06", name: "Boost Sheet", route: "/dashboard/ads/boost" },
  {
    nn: "07",
    name: "Boost Sheet · Loading",
    route: "/dashboard/ads/boost",
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "08",
    name: "Boost Sheet · Error",
    route: "/dashboard/ads/boost",
    setup: async ({ page }) => abort(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "09",
    name: "Boost Sheet · No Access",
    route: "/dashboard/ads/boost",
    actor: "kiki.adeyemi",
  },
  {
    nn: "10",
    name: "Campaign Create · Creative",
    route: "/dashboard/ads/new/creative",
    draft: true,
  },
  {
    nn: "11",
    name: "Campaign Create · Creative · Loading",
    route: "/dashboard/ads/new/creative",
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "12",
    name: "Campaign Create · Creative · Empty",
    route: "/dashboard/ads/new/creative",
    setup: async ({ page }) =>
      page.route("**/api/mock/v1/profiles/*/posts**", (r) =>
        r.fulfill({ json: { items: [], next_cursor: null } }),
      ),
  },
  {
    nn: "13",
    name: "Campaign Create · Creative · Error",
    route: "/dashboard/ads/new/creative",
    setup: async ({ page }) => abort(page, "**/api/mock/v1/profiles/*/posts**"),
  },
  {
    nn: "14",
    name: "Campaign Create · Creative · No Access",
    route: "/dashboard/ads/new/creative",
    actor: "kiki.adeyemi",
  },
  {
    nn: "15",
    name: "Campaign Create · Audience",
    route: "/dashboard/ads/new/audience",
    draft: true,
  },
  {
    nn: "16",
    name: "Campaign Create · Audience · Loading",
    route: "/dashboard/ads/new/audience",
    draft: true,
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/estimate"),
  },
  {
    nn: "17",
    name: "Campaign Create · Audience · Error",
    route: "/dashboard/ads/new/audience",
    draft: true,
    setup: async ({ page }) => fail(page, "**/api/mock/v1/ads/estimate"),
  },
  {
    nn: "18",
    name: "Campaign Create · Audience · No Access",
    route: "/dashboard/ads/new/audience",
    actor: "kiki.adeyemi",
  },
  {
    nn: "19",
    name: "Campaign Create · Budget and Dates",
    route: "/dashboard/ads/new/budget",
    draft: true,
  },
  {
    nn: "20",
    name: "Campaign Create · Budget and Dates · Loading",
    route: "/dashboard/ads/new/budget",
    draft: true,
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "21",
    name: "Campaign Create · Budget and Dates · Error",
    route: "/dashboard/ads/new/budget",
    draft: true,
    setup: async ({ page }) => abort(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "22",
    name: "Campaign Create · Budget and Dates · No Access",
    route: "/dashboard/ads/new/budget",
    actor: "kiki.adeyemi",
  },
  {
    nn: "23",
    name: "Campaign Create · Budget and Dates · Date Picker",
    route: "/dashboard/ads/new/budget",
    draft: true,
    after: async ({ page }) => {
      await page.getByRole("button", { name: /^Start Date/ }).click();
    },
  },
  {
    nn: "24",
    name: "Campaign Create · Budget and Dates · Time Picker",
    route: "/dashboard/ads/new/budget",
    draft: true,
    after: async ({ page }) => {
      await page.getByRole("button", { name: /^Start Time/ }).click();
    },
  },
  {
    nn: "25",
    name: "Campaign Create · Budget and Dates · Currency Picker",
    route: "/dashboard/ads/new/budget",
    draft: true,
    after: async ({ page }) => {
      await page.getByRole("button", { name: /^Currency/ }).click();
    },
  },
  {
    nn: "26",
    name: "Campaign Create · Review and Pay",
    route: "/dashboard/ads/new/review",
    draft: true,
  },
  {
    nn: "27",
    name: "Campaign Create · Review and Pay · Loading",
    route: "/dashboard/ads/new/review",
    draft: true,
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "28",
    name: "Campaign Create · Review and Pay · Error",
    route: "/dashboard/ads/new/review",
    draft: true,
    setup: async ({ page }) => abort(page, "**/api/mock/v1/ads/rate-card**"),
  },
  {
    nn: "29",
    name: "Campaign Create · Review and Pay · No Access",
    route: "/dashboard/ads/new/review",
    actor: "kiki.adeyemi",
  },
  {
    nn: "30",
    name: "Campaign Review · In Review",
    route: "/dashboard/ads/camp-ankara-suit/review",
    setup: async ({ page }) =>
      patchJson(page, CAMPAIGN, (b) => ({
        ...b,
        status: "in_review",
        paid: false,
      })),
  },
  {
    nn: "31",
    name: "Campaign Review · Approved",
    route: "/dashboard/ads/camp-iro-buba/review",
  },
  {
    nn: "32",
    name: "Campaign Review · Rejected",
    route: "/dashboard/ads/camp-ankara-suit/review",
    setup: async ({ page }) => patchJson(page, CAMPAIGN, rejected),
  },
  {
    nn: "33",
    name: "Campaign Review · Loading",
    route: "/dashboard/ads/camp-ankara-suit/review",
    setup: async ({ page }) => hang(page, CAMPAIGN),
  },
  {
    nn: "34",
    name: "Campaign Review · Error",
    route: "/dashboard/ads/camp-ankara-suit/review",
    setup: async ({ page }) => fail(page, CAMPAIGN),
  },
  {
    nn: "35",
    name: "Campaign Payment",
    route: "/dashboard/ads/camp-aso-oke/pay",
    setup: async ({ page }) =>
      patchJson(page, "**/api/mock/v1/ads/campaigns/camp-aso-oke", asoPay),
  },
  {
    nn: "36",
    name: "Campaign Payment · Paying",
    route: "/dashboard/ads/camp-aso-oke/pay",
    setup: async ({ page }) => {
      await patchJson(
        page,
        "**/api/mock/v1/ads/campaigns/camp-aso-oke",
        asoPay,
      );
      await hang(page, "**/api/mock/v1/ads/campaigns/camp-aso-oke/pay");
    },
    after: async ({ page }) => {
      await page.getByRole("button", { name: /^Pay / }).click();
    },
  },
  {
    nn: "37",
    name: "Campaign Payment · Paid",
    route: "/dashboard/ads/camp-aso-oke/pay",
    setup: async ({ page }) =>
      patchJson(page, "**/api/mock/v1/ads/campaigns/camp-aso-oke", asoPay),
    after: async ({ page }) => {
      await page.getByRole("button", { name: /^Pay / }).click();
      await page.getByText(/Payment received/).waitFor();
    },
  },
  {
    nn: "38",
    name: "Campaign Payment · Error",
    route: "/dashboard/ads/camp-aso-oke/pay",
    setup: async ({ page }) => {
      await patchJson(
        page,
        "**/api/mock/v1/ads/campaigns/camp-aso-oke",
        asoPay,
      );
      await fail(
        page,
        "**/api/mock/v1/ads/campaigns/camp-aso-oke/verify-payment",
      );
    },
    after: async ({ page }) => {
      await page.getByRole("button", { name: /^Pay / }).click();
      await page.getByRole("alert").waitFor();
    },
  },
  {
    nn: "39",
    name: "Campaign Detail",
    route: "/dashboard/ads/camp-ankara-suit",
  },
  {
    nn: "40",
    name: "Campaign Detail · Paused",
    route: "/dashboard/ads/camp-lace-kaftan",
  },
  {
    nn: "41",
    name: "Campaign Detail · Budget Used",
    route: "/dashboard/ads/camp-aso-oke",
    setup: async ({ page }) =>
      patchJson(page, "**/api/mock/v1/ads/campaigns/camp-aso-oke", budgetUsed),
  },
  {
    nn: "42",
    name: "Campaign Detail · Ended",
    route: "/dashboard/ads/camp-blue-gown",
  },
  {
    nn: "43",
    name: "Campaign Detail · Empty",
    route: "/dashboard/ads/camp-iro-buba",
  },
  {
    nn: "44",
    name: "Campaign Detail · Loading",
    route: "/dashboard/ads/camp-ankara-suit",
    setup: async ({ page }) => hang(page, CAMPAIGN),
  },
  {
    nn: "45",
    name: "Campaign Detail · Error",
    route: "/dashboard/ads/camp-ankara-suit",
    setup: async ({ page }) => fail(page, CAMPAIGN),
  },
  {
    nn: "46",
    name: "Campaign Detail · No Access",
    route: "/dashboard/ads/camp-ankara-suit",
    setup: async ({ page }) => fail(page, CAMPAIGN, 404),
  },
  {
    nn: "47",
    name: "Campaign Detail · Offline",
    route: "/dashboard/ads/camp-ankara-suit",
    setup: async ({ page }) => abort(page, CAMPAIGN),
  },
  {
    nn: "48",
    name: "Campaign End",
    route: "/dashboard/ads/camp-ankara-suit/end",
  },
  {
    nn: "49",
    name: "Campaign End · Loading",
    route: "/dashboard/ads/camp-ankara-suit/end",
    setup: async ({ page }) =>
      hang(page, "**/api/mock/v1/ads/campaigns/camp-ankara-suit/end"),
    after: async ({ page }) => {
      await page.getByRole("button", { name: "End Campaign" }).click();
    },
  },
  {
    nn: "50",
    name: "Campaign End · Error",
    route: "/dashboard/ads/camp-ankara-suit/end",
    setup: async ({ page }) =>
      fail(page, "**/api/mock/v1/ads/campaigns/camp-ankara-suit/end"),
    after: async ({ page }) => {
      await page.getByRole("button", { name: "End Campaign" }).click();
      await page.getByRole("alert").waitFor();
    },
  },
  {
    nn: "51",
    name: "Add Budget",
    route: "/dashboard/ads/camp-aso-oke/budget",
    setup: async ({ page }) =>
      patchJson(page, "**/api/mock/v1/ads/campaigns/camp-aso-oke", budgetUsed),
  },
  {
    nn: "52",
    name: "Add Budget · Below Minimum",
    route: "/dashboard/ads/camp-aso-oke/budget",
    setup: async ({ page }) =>
      patchJson(page, "**/api/mock/v1/ads/campaigns/camp-aso-oke", budgetUsed),
    after: async ({ page }) => {
      const field = page.getByRole("textbox", { name: "Extra Budget" });
      await field.fill("5000");
    },
  },
  {
    nn: "53",
    name: "Add Budget · Loading Estimate",
    route: "/dashboard/ads/camp-aso-oke/budget",
    setup: async ({ page }) => {
      await patchJson(
        page,
        "**/api/mock/v1/ads/campaigns/camp-aso-oke",
        budgetUsed,
      );
      await hang(page, "**/api/mock/v1/ads/estimate");
    },
  },
  {
    nn: "54",
    name: "Add Budget · Error",
    route: "/dashboard/ads/camp-aso-oke/budget",
    setup: async ({ page }) => {
      await patchJson(
        page,
        "**/api/mock/v1/ads/campaigns/camp-aso-oke",
        budgetUsed,
      );
      await fail(page, "**/api/mock/v1/ads/estimate");
    },
  },
  { nn: "55", name: "Ad Receipts", route: "/dashboard/ads/receipts" },
  {
    nn: "56",
    name: "Ad Receipts · Loading",
    route: "/dashboard/ads/receipts",
    setup: async ({ page }) => hang(page, "**/api/mock/v1/ads/receipts**"),
  },
  {
    nn: "57",
    name: "Ad Receipts · Empty",
    route: "/dashboard/ads/receipts",
    actor: "tunde.o",
  },
  {
    nn: "58",
    name: "Ad Receipts · Error",
    route: "/dashboard/ads/receipts",
    setup: async ({ page }) => abort(page, "**/api/mock/v1/ads/receipts**"),
  },
];

const only = process.env.ADS_ONLY?.split(",");

test("ads console pictures", async ({ browser, request }) => {
  test.setTimeout(3_600_000);
  mkdirSync(OUT, { recursive: true });
  const posts = await (
    await request.get("/api/mock/v1/profiles/amara.designs/posts", {
      headers: { "x-mock-actor": "amara.designs" },
    })
  ).json();
  const first = posts.items[0];
  const start = Date.now() + 4 * 86_400_000;
  const day = (ms: number) => new Date(ms).toISOString().slice(0, 10);
  const draft = {
    creativeKind: "feed",
    postId: first.id,
    mediaId: first.media[0].id,
    mediaUrl: first.media[0].url,
    postTitle: first.caption,
    headline: "Ankara wrap dress, made to measure",
    cta: "view_look",
    audienceKind: "interests",
    styleTags: ["Ankara", "Aso Oke"],
    country: "NG",
    ageRange: "18-45",
    currency: "NGN",
    budgetText: "12,500",
    startDate: day(start),
    endDate: day(start + 7 * 86_400_000),
    startTime: "09:00",
    campaignId: null,
  };

  for (const shot of SHOTS) {
    if (only && !only.includes(shot.nn)) continue;
    for (const theme of THEMES) {
      for (const { w, h } of WIDTHS) {
        await request.post("/api/mock/v1/testing/reset-ads");
        const context = await browser.newContext({
          viewport: { width: w, height: h },
          deviceScaleFactor: 1,
          colorScheme: theme === "Dark" ? "dark" : "light",
          hasTouch: w === 390,
          isMobile: w === 390,
        });
        const page = await context.newPage();
        const actor = shot.actor ?? "amara.designs";
        await page.addInitScript(
          ([who, seed, mode]) => {
            window.localStorage.setItem("apparule.theme", mode);
            window.sessionStorage.setItem("apparule.testmode.actor", who);
            if (seed) {
              window.sessionStorage.setItem("apparule.ads.draft", seed);
            }
          },
          [
            actor,
            shot.draft ? JSON.stringify(draft) : "",
            theme.toLowerCase(),
          ] as [string, string, string],
        );
        await page.goto("/signin");
        await page
          .getByRole("button", { name: /continue with google/i })
          .click();
        await page.waitForURL("**/dashboard");
        await shot.setup?.({ page, draft });
        await page.goto(shot.route);
        await page.locator("main").waitFor();
        await page.waitForTimeout(shot.setup ? 900 : 1200);
        await shot.after?.({ page, draft });
        await page.waitForTimeout(700);
        await page.addStyleTag({
          content: "nextjs-portal { display: none !important; }",
        });
        await page.screenshot({
          path: `${OUT}/11-${shot.nn} ${theme} ${shot.name} ${w}.png`,
          clip: { x: 0, y: 0, width: Math.min(w, 1400), height: h },
        });
        await context.close();
      }
    }
  }
});
