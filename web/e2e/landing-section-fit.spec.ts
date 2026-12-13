// G7, no landing section cuts its content (owner, 12 Dec 2026: "the hero
// section does not use a fixed height, it uses a min height"): at desktop
// 1440x900, iPad 834 and phone 390, every `main > section` is scrolled to and
// every visible in-flow box inside it (the floating objects and backdrop are
// decoration and are left out) lies inside the section's box, and the section
// does not clip vertically. The hero's Runway Walk card keeps the film's own
// 9:16 shape. Each rule prints what it read and fails when it reads nothing.
import { expect, test } from "@playwright/test";
import { newView, openLanding } from "./landing-guard-kit";
import type { View } from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const VIEWS: View[] = [
  { name: "desktop 1440", width: 1440, height: 900 },
  { name: "iPad 834", width: 834, height: 1194 },
  { name: "phone 390", width: 390, height: 844 },
];

interface Finding {
  section: string;
  what: string;
}

async function measure(
  sections: number,
): Promise<{ read: number; boxes: number; film: number; findings: Finding[] }> {
  const all = [...document.querySelectorAll("main > section")];
  const findings: Finding[] = [];
  let boxes = 0;
  let film = 0;
  for (let i = 0; i < sections; i++) {
    const section = all[i] as HTMLElement;
    const name = section.id || `section ${i}`;
    section.scrollIntoView({ block: "start" });
    await new Promise((r) => setTimeout(r, 350));
    const cs = getComputedStyle(section);
    if (["clip", "hidden"].includes(cs.overflowY))
      findings.push({ section: name, what: `overflow-y is ${cs.overflowY}` });
    const box = section.getBoundingClientRect();
    for (const el of section.querySelectorAll("*")) {
      if (el.closest(".ln-backdrop,[data-morph]")) continue;
      let decoration = false;
      for (
        let a: Element | null = el;
        a && a !== section;
        a = a.parentElement
      ) {
        const s = getComputedStyle(a);
        if (
          s.position === "fixed" ||
          (s.position === "absolute" && s.pointerEvents === "none") ||
          s.display === "none" ||
          s.visibility === "hidden"
        ) {
          decoration = true;
          break;
        }
      }
      if (decoration) continue;
      const b = el.getBoundingClientRect();
      if (b.width < 2 || b.height < 2) continue;
      boxes++;
      if (b.bottom > box.bottom + 1 || b.top < box.top - 1)
        findings.push({
          section: name,
          what: `${el.tagName.toLowerCase()}.${String(el.className).slice(0, 40)} runs ${Math.round(b.top - box.top)} to ${Math.round(b.bottom - box.top)} in a ${Math.round(box.height)} px section`,
        });
    }
  }
  const tile = document.querySelector<HTMLElement>(
    '#top [data-testid="runway-video"]',
  )?.parentElement;
  if (tile) {
    film++;
    const b = tile.getBoundingClientRect();
    if (Math.abs(b.width / b.height - 9 / 16) > 0.01)
      findings.push({
        section: "top",
        what: `the Runway Walk card is ${Math.round(b.width)} by ${Math.round(b.height)}, not 9:16`,
      });
  }
  return { read: sections, boxes, film, findings: findings.slice(0, 8) };
}

for (const view of VIEWS)
  test(`G7 ${view.name}: no section cuts its content`, async ({ browser }) => {
    const { context, page } = await newView(browser, view, "light");
    await noWebGL(page);
    await openLanding(page);
    const count = await page.evaluate(
      () => document.querySelectorAll("main > section").length,
    );
    const got = await page.evaluate(measure, count);
    console.info(
      `G7 ${view.name}: read ${got.read} sections, ${got.boxes} boxes, ${got.film} film card; ${got.findings.length} findings`,
    );
    expect(got.read, "sections read").toBeGreaterThan(0);
    expect(got.boxes, "boxes read").toBeGreaterThan(0);
    expect(got.film, "film card read").toBe(1);
    expect(got.findings).toEqual([]);
    await context.close();
  });
