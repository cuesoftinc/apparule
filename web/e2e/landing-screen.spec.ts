// G6, every section is at least one screen tall (owner, 10 Dec 2026: "take way
// each scrolling section occupies atleast the height of the dispaly"): at 390,
// 744, 834, 1180 and 1440 wide, Light and Dark, with the motion layer off, on
// and under Reduce Motion, in the edition the server was built for, every
// `main > section` (the footer sits outside `main`) is at least the viewport
// tall (100svh, 1 px tolerance) through a computed `min-height` that is not 0,
// its content is centred in the room its padding leaves (the free space above
// and below the content is equal, ±1 px), nothing overflows sideways, and the
// sections come in the page's order. A section taller than the screen grows and
// is never clipped (its height is read, not capped). The footer keeps its
// natural height. Each rule prints what it read and fails when it reads
// nothing.
import { expect, test } from "@playwright/test";
import { EDITION, THEMES, newView, openLanding } from "./landing-guard-kit";
import type { Theme, View } from "./landing-guard-kit";
import { IPAD_UA, IPHONE_UA, noWebGL } from "./slideshow-helpers";

const VIEWS_SCREEN: View[] = [
  {
    name: "phone 390",
    width: 390,
    height: 844,
    touch: true,
    userAgent: IPHONE_UA,
  },
  {
    name: "iPad 744",
    width: 744,
    height: 1133,
    touch: true,
    userAgent: IPAD_UA,
  },
  {
    name: "iPad 834",
    width: 834,
    height: 1194,
    touch: true,
    userAgent: IPAD_UA,
  },
  { name: "desktop 1180", width: 1180, height: 820, touch: false },
  { name: "desktop 1440", width: 1440, height: 900, touch: false },
];

const MODES = [
  { name: "motion off", motionOff: true, reducedMotion: "no-preference" },
  { name: "motion on", motionOff: false, reducedMotion: "no-preference" },
  { name: "reduced motion", motionOff: false, reducedMotion: "reduce" },
] as const;

/** The page's sections in order: the commercial edition's eight, then the open-source edition's five (the Final call has no id of its own). */
const COMMERCIAL_IDS = [
  "top",
  "marketplace",
  "how-it-works",
  "scenes",
  "designers",
  "fashion-weeks",
  "trust",
  "get-the-app",
];
const OPEN_SOURCE_IDS = [
  "developers",
  "self-host",
  "faq",
  "community",
  "final-call",
];
const EXPECTED_IDS =
  EDITION === "open-source"
    ? [...COMMERCIAL_IDS, ...OPEN_SOURCE_IDS]
    : COMMERCIAL_IDS;

interface Row {
  key: string;
  height: number;
  minHeight: number;
  paddingTop: number;
  paddingBottom: number;
  freeTop: number;
  freeBottom: number;
  contentTop: number;
  centred: boolean;
  left: number;
  right: number;
  scrollOver: number;
}

interface Read {
  innerHeight: number;
  innerWidth: number;
  navHeight: number;
  rows: Row[];
  mainChildren: number;
  firstTop: number;
  pageOver: number;
  footer: { height: number; minHeight: string } | null;
}

/** In the page: every `main > section`, measured at the top of the page. */
function read(): Read {
  const absolute = (el: Element) => {
    const position = getComputedStyle(el).position;
    return position === "absolute" || position === "fixed";
  };
  const rows: Row[] = [...document.querySelectorAll("main > section")].map(
    (el) => {
      const section = el as HTMLElement;
      const box = section.getBoundingClientRect();
      const cs = getComputedStyle(section);
      const content = [...section.children].filter(
        (child) =>
          !absolute(child) &&
          !child.classList.contains("ln-backdrop") &&
          child.getClientRects().length > 0,
      );
      const top = Math.min(
        ...content.map((c) => c.getBoundingClientRect().top),
      );
      const bottom = Math.max(
        ...content.map((c) => c.getBoundingClientRect().bottom),
      );
      const paddingTop = parseFloat(cs.paddingTop);
      const paddingBottom = parseFloat(cs.paddingBottom);
      return {
        key:
          section.id ||
          (section.querySelector('[data-testid="final-call"]')
            ? "final-call"
            : ""),
        height: box.height,
        minHeight: parseFloat(cs.minHeight) || 0,
        paddingTop,
        paddingBottom,
        // the room each side of the content, past the section's own padding
        freeTop: top - box.top - paddingTop,
        freeBottom: box.bottom - bottom - paddingBottom,
        contentTop: top - box.top,
        centred: cs.justifyContent === "center",
        left: box.left,
        right: box.right,
        scrollOver: section.scrollWidth - section.clientWidth,
      };
    },
  );
  const landing = document.querySelector<HTMLElement>(".landing")!;
  const navHeight = parseFloat(
    getComputedStyle(landing).getPropertyValue("--landing-nav-h"),
  );
  const footer = document.querySelector<HTMLElement>(".landing > footer");
  const first = document.querySelector("main > section");
  return {
    innerHeight: window.innerHeight,
    innerWidth: window.innerWidth,
    navHeight,
    rows,
    mainChildren: document.querySelector("main")?.children.length ?? 0,
    firstTop: first ? first.getBoundingClientRect().top + window.scrollY : -1,
    pageOver:
      document.documentElement.scrollWidth -
      document.documentElement.clientWidth,
    footer: footer
      ? {
          height: footer.getBoundingClientRect().height,
          minHeight: getComputedStyle(footer).minHeight,
        }
      : null,
  };
}

/** Walks the page once so lazy pictures take their place, then returns to the top. */
async function settle(page: import("@playwright/test").Page) {
  const total = await page.evaluate(
    () => document.documentElement.scrollHeight,
  );
  const view = await page.evaluate(() => window.innerHeight);
  for (let y = 0; y < total; y += Math.round(view / 2)) {
    await page.evaluate((to) => window.scrollTo(0, to), y);
    await page.waitForTimeout(40);
  }
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.waitForTimeout(250);
}

for (const view of VIEWS_SCREEN)
  for (const theme of THEMES)
    for (const mode of MODES)
      test(`G6 ${EDITION} ${view.name} ${theme} ${mode.name}: every section is at least one screen tall, its content centred`, async ({
        browser,
      }) => {
        const { context, page } = await newView(browser, view, theme as Theme, {
          motionOff: mode.motionOff,
          reducedMotion: mode.reducedMotion,
        });
        await noWebGL(page);
        await openLanding(page);
        await settle(page);
        const got = await page.evaluate(read);
        const out: string[] = [];
        const centredRows = got.rows.filter((r) => r.centred).length;

        // the sections, in the page's order
        const keys = got.rows.map((r) => r.key);
        if (JSON.stringify(keys) !== JSON.stringify(EXPECTED_IDS))
          out.push(
            `sections are ${keys.join(", ")}, not ${EXPECTED_IDS.join(", ")}`,
          );
        // nothing sits in main but those sections
        if (got.mainChildren !== got.rows.length)
          out.push(
            `main holds ${got.mainChildren} children and ${got.rows.length} are sections`,
          );
        // the page starts at the top edge, under the floating bar
        if (Math.abs(got.firstTop) > 1)
          out.push(
            `the first section starts ${got.firstTop} px down, not at 0`,
          );

        for (const row of got.rows) {
          const at = `${row.key || "section"}`;
          if (row.height < got.innerHeight - 1)
            out.push(
              `${at} is ${row.height.toFixed(1)} px tall, under the ${got.innerHeight} px screen`,
            );
          if (row.minHeight === 0) out.push(`${at} has a min-height of 0`);
          else if (row.minHeight < got.innerHeight - 1)
            out.push(
              `${at} min-height is ${row.minHeight.toFixed(1)} px, under the ${got.innerHeight} px screen`,
            );
          if (!row.centred)
            out.push(`${at} does not centre its content vertically`);
          if (Math.abs(row.freeTop - row.freeBottom) > 1)
            out.push(
              `${at} content is not centred: ${row.freeTop.toFixed(1)} px free above, ${row.freeBottom.toFixed(1)} below`,
            );
          if (row.freeTop < -1 || row.freeBottom < -1)
            out.push(
              `${at} content runs into the section's padding (${row.freeTop.toFixed(1)} above, ${row.freeBottom.toFixed(1)} below)`,
            );
          if (row.key === "top" && row.contentTop < got.navHeight - 1)
            out.push(
              `the hero's content starts ${row.contentTop.toFixed(1)} px down, under the ${got.navHeight} px bar`,
            );
          if (row.left < -1 || row.right > got.innerWidth + 1)
            out.push(
              `${at} runs ${row.left.toFixed(1)} to ${row.right.toFixed(1)} across a ${got.innerWidth} px screen`,
            );
          if (row.scrollOver > 1)
            out.push(`${at} scrolls sideways by ${row.scrollOver} px`);
        }
        if (got.pageOver > 0)
          out.push(`the page overflows sideways by ${got.pageOver} px`);

        // the footer keeps its natural height: not forced to a screen
        if (!got.footer) out.push("no footer found");
        else {
          if (parseFloat(got.footer.minHeight) >= got.innerHeight - 1)
            out.push(`the footer's min-height is ${got.footer.minHeight}`);
          if (view.width >= 1440 && got.footer.height >= got.innerHeight)
            out.push(
              `the footer is ${got.footer.height.toFixed(1)} px tall, a screen or more`,
            );
        }

        console.info(
          `G6 ${EDITION} ${view.name} ${theme} ${mode.name}: read ${got.rows.length} sections (${centredRows} centred), heights ${got.rows
            .map((r) => Math.round(r.height))
            .join(
              "/",
            )} against a ${got.innerHeight} px screen, footer ${got.footer ? Math.round(got.footer.height) : "missing"} px; ${out.length} findings`,
        );
        expect(got.rows.length, "sections read").toBe(EXPECTED_IDS.length);
        expect(centredRows, "centred sections read").toBeGreaterThan(0);
        expect(out).toEqual([]);
        await context.close();
      });
