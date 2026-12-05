// Measures the stage caption's text boxes in Chromium at 390, 744, 834, 1024 and 1440 px for every event and writes src/data/fashion-caption-boxes.json (the hash of the copy and font settings is recorded by `make caption-boxes`). Needs the web app serving (BASE, default http://127.0.0.1:3311).
import { writeFileSync } from "node:fs";
import { chromium } from "@playwright/test";

const BASE = process.env.BASE ?? "http://127.0.0.1:3311";
const OUT = new URL("../src/data/fashion-caption-boxes.json", import.meta.url);
const VIEWS = [
  [390, 844, true],
  [744, 1133, true],
  [834, 1194, true],
  [1024, 1366, true],
  [1440, 900, false],
];
const SLUG = (src) => src.split("/").pop().replace("-1280.webp", "");

const browser = await chromium.launch();
const events = {};
let today = "";
for (const [width, height, touch] of VIEWS) {
  const context = await browser.newContext({
    viewport: { width, height },
    deviceScaleFactor: 1,
    hasTouch: touch,
    isMobile: touch,
  });
  const page = await context.newPage();
  await page.goto(`${BASE}/`);
  await page.getByTestId("fashion-track").waitFor();
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(800);
  const rows = await page.evaluate(() => {
    const stage = document.querySelector('[data-testid="fashion-stage"]');
    const s = stage.getBoundingClientRect();
    const pictures = [
      ...stage.querySelectorAll('[data-testid="fashion-picture"] img'),
    ].map((i) => i.getAttribute("src"));
    const captions = [
      ...stage.querySelectorAll('[data-testid="fashion-caption"]'),
    ];
    for (const caption of captions) caption.style.transform = "none";
    return captions.map((caption, index) => {
      const boxes = [];
      for (const el of caption.querySelectorAll(
        'h3, [data-testid="fashion-dateline"] > span',
      )) {
        const range = document.createRange();
        range.selectNodeContents(el);
        for (const q of range.getClientRects()) {
          boxes.push([
            el.tagName === "H3" ? "n" : "s",
            q.left - s.left,
            q.top - s.top,
            q.width,
            q.height,
          ]);
        }
      }
      return {
        src: pictures[index],
        boxes,
        stage: [Math.round(s.width), Math.round(s.height)],
      };
    });
  });
  for (const { src, boxes, stage } of rows) {
    (events[SLUG(src)] ??= {})[width] = {
      stage,
      boxes: boxes.map(([kind, x, y, w, h]) => [
        kind,
        Math.round(x),
        Math.round(y),
        Math.round(w),
        Math.round(h),
      ]),
    };
  }
  await context.close();
}
await browser.close();
today = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Africa/Lagos",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
}).format(new Date());
writeFileSync(
  OUT,
  `${JSON.stringify({ meta: { today, hash: "" }, events }, null, 2)}\n`,
);
console.log(
  `measured ${Object.keys(events).length} events at ${VIEWS.length} widths for ${today}`,
);
