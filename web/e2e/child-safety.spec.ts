// The public pages (child safety standards for Google Play, support, account
// deletion): each answers signed out and, at every width in Light and Dark
// (iPad widths with touch), never side-scrolls or leaves a word alone on a
// last line anywhere on the page, the nav and the footer included; the child
// safety On This Page links land on their sections below the sticky nav, and
// its Ages and Protections lists start on one line. Every page is read once
// its fonts, reveals and transitions have settled, and read twice the same.
// Runs in TEST_MODE.
import {
  expect,
  test,
  type Browser,
  type BrowserContext,
  type Page,
} from "@playwright/test";

const PATH = "/child-safety";
const SECTIONS = [
  "our-standards",
  "who-can-use-apparule",
  "how-to-report",
  "what-we-do-with-reports",
  "contact",
];

const PAGES = [
  { path: "/child-safety", blocks: 120 },
  { path: "/support", blocks: 40 },
  { path: "/delete-account", blocks: 60 },
] as const;
const THEMES = ["light", "dark"] as const;
const WIDTHS = [360, 390, 744, 834, 1280];
// The owner's iPad is 744 CSS px wide in portrait: tablet widths run with touch.
const IPAD_UA =
  "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

async function context(
  browser: Browser,
  width: number,
  theme: (typeof THEMES)[number],
  baseURL: string | undefined,
): Promise<BrowserContext> {
  const touch = width === 744 || width === 834;
  const ctx = await browser.newContext({
    baseURL,
    viewport: { width, height: 900 },
    colorScheme: theme,
    ...(touch ? { hasTouch: true, isMobile: true, userAgent: IPAD_UA } : {}),
  });
  await ctx.addInitScript((value) => {
    try {
      localStorage.setItem("apparule.theme", value);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, theme);
  return ctx;
}

// No finite, time-driven animation or transition is running (looping ones
// never end, and the scroll-driven reading progress bar follows the scroll).
function running() {
  return document
    .getAnimations()
    .filter(
      (a) =>
        a.playState === "running" &&
        a.timeline === document.timeline &&
        a.effect?.getComputedTiming().iterations !== Infinity,
    ).length;
}

// Every scroll reveal that can be seen and is not yet finished.
function waitingReveals() {
  const motion = document
    .querySelector(".landing")
    ?.getAttribute("data-motion");
  if (!motion || motion === "off") return 0;
  return [
    ...document.querySelectorAll<HTMLElement>(
      '[data-reveal="view"]:not([data-state="done"])',
    ),
  ].filter((el) => el.getClientRects().length > 0).length;
}

// The settled page: fonts loaded, every reveal scrolled into view and
// finished, then back at the top with nothing still moving.
async function open(page: Page, path: string) {
  await page.goto(path);
  await expect(page.locator("main")).toBeVisible();
  await page.evaluate(() => document.fonts.ready);
  await page.evaluate(async () => {
    const frame = () =>
      new Promise((done) =>
        requestAnimationFrame(() => requestAnimationFrame(done)),
      );
    const step = Math.max(200, Math.floor(window.innerHeight / 2));
    for (let y = 0; y < document.documentElement.scrollHeight; y += step) {
      window.scrollTo(0, y);
      await frame();
    }
    window.scrollTo(0, document.documentElement.scrollHeight);
    await frame();
  });
  await expect
    .poll(() => page.evaluate(waitingReveals), { timeout: 20_000 })
    .toBe(0);
  await page.evaluate(() => window.scrollTo(0, 0));
  await expect.poll(() => page.evaluate(running), { timeout: 10_000 }).toBe(0);
  await page.evaluate(
    () =>
      new Promise((done) =>
        requestAnimationFrame(() => requestAnimationFrame(done)),
      ),
  );
}

// Every text block of the page whose text wraps: the words on its last line.
// Returns the blocks whose last line holds one word, and how many blocks of
// the footer were read. Line breaks are layout: the scroll poses (a card
// tilted on its way in or out, a word sliding up) are lifted while reading,
// so a tilted line never reads as one line per word.
function loneWords() {
  const rest = document.createElement("style");
  rest.textContent =
    "*, *::before, *::after { transform: none !important; rotate: none !important; scale: none !important; translate: none !important; transition: none !important; animation: none !important; }";
  document.head.append(rest);
  // Inline: page.evaluate sends this one function to the page.
  function readLines() {
    const blocks = [
      ...document.querySelectorAll<HTMLElement>(
        "body :is(h1, h2, h3, p, span, a, li)",
      ),
    ].filter((el) =>
      [...el.childNodes].some(
        (n) => n.nodeType === Node.TEXT_NODE && (n.textContent ?? "").trim(),
      ),
    );
    const lone: string[] = [];
    let wrapped = 0;
    let footer = 0;
    for (const el of blocks) {
      const tops: number[] = [];
      for (const node of el.childNodes) {
        if (node.nodeType !== Node.TEXT_NODE) continue;
        const text = node.textContent ?? "";
        for (const match of text.matchAll(/\S+/g)) {
          const range = document.createRange();
          range.setStart(node, match.index ?? 0);
          range.setEnd(node, (match.index ?? 0) + match[0].length);
          const rect = range.getClientRects()[0];
          if (rect && rect.width > 0) tops.push(Math.round(rect.top));
        }
      }
      if (tops.length === 0) continue;
      if (el.closest("footer")) footer += 1;
      const last = Math.max(...tops);
      const lines = new Set(tops).size;
      if (lines < 2) continue;
      wrapped += 1;
      if (tops.filter((top) => Math.abs(top - last) <= 2).length === 1)
        lone.push(el.textContent?.trim() ?? "");
    }
    return { blocks: blocks.length, wrapped, footer, lone };
  }
  try {
    return readLines();
  } finally {
    rest.remove();
  }
}

for (const { path, blocks } of PAGES)
  test.describe(`Public page ${path}`, () => {
    test("answers 200 signed out", async ({ page }) => {
      const response = await page.goto(path);
      expect(response?.status()).toBe(200);
      await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    });

    for (const theme of THEMES)
      for (const width of WIDTHS) {
        test(`${theme} ${width}: no overflow and no lone last word`, async ({
          browser,
          baseURL,
        }) => {
          const ctx = await context(browser, width, theme, baseURL);
          try {
            const page = await ctx.newPage();
            await open(page, path);
            expect(
              await page.evaluate(() => document.documentElement.dataset.theme),
            ).toBe(theme);
            const overflow = await page.evaluate(
              () =>
                document.documentElement.scrollWidth -
                document.documentElement.clientWidth,
            );
            expect(overflow).toBeLessThanOrEqual(0);
            const wrap = await page.evaluate(loneWords);
            console.log(
              `${path} ${theme} ${width}: ${wrap.blocks} text blocks (${wrap.footer} in the footer), ${wrap.wrapped} wrapped, ${wrap.lone.length} lone last words`,
            );
            expect(wrap.blocks).toBeGreaterThan(blocks);
            expect(wrap.footer).toBeGreaterThan(15);
            expect(wrap.wrapped).toBeGreaterThan(0);
            expect(wrap.lone).toEqual([]);
            // The settled layout reads the same a moment later.
            await page.waitForTimeout(500);
            expect(await page.evaluate(loneWords)).toEqual(wrap);
          } finally {
            await ctx.close();
          }
        });
      }
  });

test.describe("Child safety standards", () => {
  for (const width of [744, 834, 1280])
    test(`${width}: the Ages and Protections lists start on one line`, async ({
      browser,
      baseURL,
    }) => {
      const ctx = await context(browser, width, "light", baseURL);
      try {
        const page = await ctx.newPage();
        await open(page, PATH);
        const tops = await page.evaluate(() =>
          ["ages-heading", "protections-heading"].map(
            (id) =>
              document
                .querySelector(`ul[aria-labelledby="${id}"]`)
                ?.getBoundingClientRect().top ?? Number.NaN,
          ),
        );
        console.log(`${PATH} ${width}: list tops ${tops.join(", ")}`);
        expect(tops.every(Number.isFinite)).toBe(true);
        expect(Math.abs(tops[0] - tops[1])).toBeLessThanOrEqual(1);
      } finally {
        await ctx.close();
      }
    });

  test("names Apparule and CSAE", async ({ page }) => {
    await page.goto(PATH);
    await expect(
      page.getByRole("heading", {
        level: 1,
        name: "Apparule Child Safety Standards",
      }),
    ).toBeVisible();
    await expect(page.locator("main")).toContainText("CSAE");
  });

  test("states the age step, report paths and staff actions the product has today", async ({
    page,
  }) => {
    await page.goto(PATH);
    const main = page.locator("main");
    for (const line of [
      "If you are 13 to 17, a parent or guardian must agree before you can use Apparule.",
      "Choosing 13 to 17 asks for a parent or guardian’s email, and we email them a link to approve the account. Until they approve, the account can’t use Apparule: it opens only on its Parent Approval screen, and no one else can see it.",
      "A parent or guardian who approved can withdraw it at any time from the same link. The account goes back to its Parent Approval screen, and a new link can go only to them.",
      "The account stays on its Parent Approval screen, and a new link can be sent from there. After a decline, it can go only to the parent or guardian who declined.",
      "On a post in the feed, a story, or a Reel in the Reels tab:",
      "Under a post or a Reel, or in a live stream’s chat:",
      "On their profile, tap More (⋯) and choose Report Profile.",
      "In a chat, press and hold a message and choose Report.",
      "On their profile, tap More (⋯) and choose Block (followed by their @handle).",
      "After a report, tap Block (followed by their name) when the Report sent sheet offers it.",
      "To unblock, open Settings, then Account and Data, Privacy and Consent and Blocked Accounts.",
      "Staff hide the post, Reel, comment, story or event, end the live stream, stop the account from messaging or suspend it.",
    ])
      await expect(main).toContainText(line);
    for (const gone of [
      "asks for a parent or guardian’s email and a tick",
      "group member",
    ])
      await expect(main).not.toContainText(gone);
  });

  test("On This Page links scroll each section below the nav", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(PATH);
    const contents = page.getByRole("navigation", { name: "On This Page" });
    for (const id of SECTIONS) {
      await contents.locator(`a[href="#${id}"]`).click();
      await expect(page).toHaveURL(new RegExp(`#${id}$`));
      await expect
        .poll(() =>
          page.evaluate((sectionId) => {
            const top = document
              .getElementById(sectionId)
              ?.getBoundingClientRect().top;
            const nav = document
              .querySelector('nav[aria-label="Home"]')
              ?.getBoundingClientRect().height;
            if (top === undefined || nav === undefined)
              return Number.POSITIVE_INFINITY;
            const atBottom =
              window.scrollY + window.innerHeight >=
              document.documentElement.scrollHeight - 1;
            return atBottom && top >= nav - 2 ? 0 : Math.abs(top - nav);
          }, id),
        )
        .toBeLessThanOrEqual(2);
      await page.evaluate(() => window.scrollTo(0, 0));
    }
  });
});
