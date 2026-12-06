import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { LandingPage } from "./LandingPage";
import { StoreBadge, STORE_URLS } from "./StoreBadge";
import {
  DESIGNER_PHONES,
  FOOTER,
  GET_PHONES,
  HERO_DESIGNER,
  HERO_POST,
  HOW_PHONES,
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  NAV_LINKS,
  SCENE_RULES,
  SCENES,
  SPONSORED,
  TRUST_PHONES,
} from "./landing-content";
import {
  LANDING_PICTURES,
  LANDING_WIDTHS,
  PHONE_SCREENS,
  PHONE_THEMES,
  PHONE_WIDTHS,
} from "./landing-pictures";

vi.mock("@/components/home/FashionCalendar", () => ({
  FashionCalendar: () => (
    <section id="fashion-weeks" aria-label="Fashion weeks" />
  ),
}));

const PUBLIC = join(__dirname, "../../../public/landing");

describe("LandingPage", () => {
  it("renders the frames' sections in order with one h1", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
    const ids = [...container.querySelectorAll("main > section")].map(
      (s) => s.id,
    );
    expect(ids).toEqual([
      "top",
      "marketplace",
      "how-it-works",
      "scenes",
      "designers",
      "fashion-weeks",
      "trust",
      "get-the-app",
    ]);
  });

  it("the motion layer adds only attributes: every section has a ground, the page a progress hairline, and nothing is hidden before script sets the mode", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const sections = [...container.querySelectorAll("main > section")].filter(
      (s) => s.id !== "fashion-weeks",
    );
    for (const section of sections)
      expect(section, section.id).toHaveAttribute("data-section");
    expect(container.querySelectorAll(".ln-progress")).toHaveLength(1);
    expect(container.querySelectorAll("[data-reveal]").length).toBeGreaterThan(
      40,
    );
    expect(
      container.querySelector(".landing")?.getAttribute("data-motion") ?? "off",
    ).toBe("off");
    for (const el of container.querySelectorAll<HTMLElement>("[data-reveal]"))
      expect(el.style.opacity).toBe("");
  });

  it("every in-page link lands on a section that exists", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const anchors = [
      ...container.querySelectorAll<HTMLAnchorElement>('a[href^="#"]'),
    ]
      .map((a) => a.getAttribute("href")!.slice(1))
      .filter(Boolean);
    expect(anchors.length).toBeGreaterThan(8);
    for (const id of anchors)
      expect(container.querySelector(`[id="${id}"]`), id).not.toBeNull();
    for (const link of NAV_LINKS) expect(anchors).toContain(link.href.slice(1));
  });

  it("carries the footer's three columns and the verbatim legal line", () => {
    render(<LandingPage today="2026-12-06" />);
    const footer = screen.getByRole("contentinfo");
    for (const column of FOOTER.columns) {
      const nav = within(footer).getByRole("navigation", {
        name: column.heading,
      });
      expect(within(nav).getAllByRole("link")).toHaveLength(
        column.links.length,
      );
    }
    expect(footer).toHaveTextContent(
      "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.",
    );
  });

  it("shows prices with the symbol, never a currency code (C60)", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(container.textContent).not.toMatch(/\b(NGN|GBP|USD|EUR)\b/);
    for (const look of [...Object.values(LOOKS), ...Object.values(SPONSORED)])
      expect(container.textContent).toContain(look.price);
    expect(HERO_POST.price).toMatch(/^£/);
  });

  it("makes no sample control tappable: Follow, like and save are plain markup", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    // The Runway Walk clip's play button is the one real control.
    const buttons = [...container.querySelectorAll("button")];
    expect(buttons.map((b) => b.dataset.testid)).toEqual(["runway-play"]);
  });

  it("draws every icon from the Figma set: no library icon, Save is the hanger, rings are solid", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(container.querySelectorAll("svg.lucide")).toHaveLength(0);
    expect(
      container.querySelectorAll("svg[data-glyph]").length,
    ).toBeGreaterThan(12);
    expect(
      container.querySelectorAll("svg[data-glyph='hanger']").length,
    ).toBeGreaterThan(0);
    for (const ring of container.querySelectorAll("[data-story-ring]")) {
      expect(ring.className).toContain("border-solid");
      expect(ring.className).not.toContain("dashed");
    }
    expect(container.textContent).toContain(MARKET_POST.reposts);
    expect(container.textContent).toContain(MARKET_POST.shares);
  });

  it("no element carries two text colours: the role's own colour is the one drawn", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const clashes: string[] = [];
    let read = 0;
    for (const el of container.querySelectorAll("[class]")) {
      const colours = el.className
        .toString()
        .split(/\s+/)
        .filter((name) => /^text-ln-/.test(name));
      if (colours.length > 0) read += 1;
      if (colours.length > 1) clashes.push(colours.join(" + "));
    }
    expect(read).toBeGreaterThan(40);
    expect(clashes).toEqual([]);
  });

  it("renders three scroll scenes with a title and one caption each, and no stills or scroll labels", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(SCENES.map((scene) => scene.id)).toEqual([
      "garment",
      "body",
      "runway",
    ]);
    const stages = container.querySelectorAll("section[data-scene]");
    expect(stages).toHaveLength(3);
    SCENES.forEach((scene, index) => {
      const stage = stages[index] as HTMLElement;
      expect(
        within(stage).getByRole("heading", { name: scene.title }),
      ).toBeTruthy();
      expect(within(stage).getAllByRole("img")).toHaveLength(1);
      expect(stage.querySelector("canvas")).not.toBeNull();
      expect(stage.querySelector("img")).toBeNull();
      expect(stage).toHaveTextContent(scene.steps[0].caption);
      expect(scene.steps[0].at).toBe(0);
      const marks = scene.steps.map((step) => step.at);
      expect([...marks].sort((a, b) => a - b)).toEqual(marks);
    });
    expect(container.textContent).not.toMatch(/Scroll \d+%/);
    expect(SCENE_RULES.rules).toHaveLength(3);
  });

  it("How It Works carries its five steps and only app screens, no scene stills", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const how = container.querySelector("#how-it-works") as HTMLElement;
    expect(how.querySelectorAll("ol > li")).toHaveLength(5);
    for (const img of how.querySelectorAll("img"))
      expect(img.getAttribute("src") ?? "").toContain("/landing/phone-");
  });
});

describe("scene assets", () => {
  const MODELS = join(PUBLIC, "models");

  it("the baked runway walk closes its loop and carries every bone", () => {
    const walk = JSON.parse(readFileSync(join(MODELS, "walk.json"), "utf8"));
    expect(walk.speed).toBeGreaterThan(0.3);
    expect(walk.bones).toContain("hips");
    const { cycle } = walk;
    const last = cycle.times.length - 1;
    expect(cycle.times[last]).toBeCloseTo(cycle.duration, 3);
    for (const bone of walk.bones) {
      expect(cycle.q[bone]).toHaveLength(cycle.times.length * 4);
      expect(cycle.q[bone].slice(-4)).toEqual(cycle.q[bone].slice(0, 4));
    }
    expect(cycle.hips.slice(-3)).toEqual(cycle.hips.slice(0, 3));
  });

  it("every file in the scene models folder is listed in its licence record", () => {
    const record = readFileSync(join(MODELS, "ASSET-LICENSES.md"), "utf8");
    for (const file of readdirSync(MODELS).filter(
      (f) => f !== "ASSET-LICENSES.md",
    ))
      expect(record, file).toContain(file);
  });
});

describe("landing pictures", () => {
  it("every picture in the manifest has its variants on disk", () => {
    for (const slug of Object.keys(LANDING_PICTURES))
      for (const width of LANDING_WIDTHS)
        expect(
          existsSync(join(PUBLIC, `${slug}.w${width}.webp`)),
          `${slug} ${width}`,
        ).toBe(true);
  });

  it("every picture the content names is in the manifest", () => {
    const named = [
      HERO_POST.picture,
      MARKET_POST.picture,
      HERO_DESIGNER.picture,
      MARKET_DESIGNER.picture,
      ...Object.values(LOOKS).map((l) => l.picture),
      ...Object.values(SPONSORED).map((l) => l.picture),
    ];
    for (const picture of named)
      expect(LANDING_PICTURES).toHaveProperty(picture);
  });

  it("every phone screen has both themes at both widths on disk", () => {
    for (const screen of PHONE_SCREENS)
      for (const theme of PHONE_THEMES)
        for (const width of PHONE_WIDTHS)
          expect(
            existsSync(join(PUBLIC, `phone-${screen}-${theme}.w${width}.webp`)),
            `${screen} ${theme} ${width}`,
          ).toBe(true);
  });

  it("no photograph is used twice on the page, and each phone screen appears once", () => {
    const photos = [
      HERO_POST.picture,
      MARKET_POST.picture,
      HERO_DESIGNER.picture,
      MARKET_DESIGNER.picture,
      "look-red-carpet",
      ...Object.values(LOOKS).map((l) => l.picture),
      ...Object.values(SPONSORED).map((l) => l.picture),
    ];
    expect(new Set(photos).size).toBe(photos.length);
    const phones = [
      ...HOW_PHONES,
      ...DESIGNER_PHONES,
      ...TRUST_PHONES,
      ...GET_PHONES,
    ].map((p) => p.screen);
    expect(new Set(phones).size).toBe(phones.length);
    for (const phone of [
      ...HOW_PHONES,
      ...DESIGNER_PHONES,
      ...TRUST_PHONES,
      ...GET_PHONES,
    ])
      expect(phone.alt.length).toBeGreaterThan(20);
  });

  it("the Figma pictures are in the page: no picture file is left unused", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const html = container.innerHTML;
    // the mock Reels and live screens use these two outside the landing
    const outside = new Set(["look-kaftan", "gele-portrait"]);
    for (const slug of Object.keys(LANDING_PICTURES))
      if (!outside.has(slug))
        expect(html, slug).toContain(`/landing/${slug}.w960.webp`);
  });

  it("the store badge artwork is on disk", () => {
    for (const file of [
      "google-play.png",
      "apple-base.svg",
      "apple-logo.svg",
      "apple-store.svg",
      "apple-download.svg",
    ])
      expect(existsSync(join(PUBLIC, "store", file)), file).toBe(true);
  });
});

describe("StoreBadge", () => {
  it("is a picture, not a control, until the store listing URL is set", () => {
    expect(STORE_URLS.appStore).toBeNull();
    render(<StoreBadge store="appStore" />);
    expect(
      screen.getByRole("img", { name: "Download on the App Store" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("link")).toBeNull();
  });
});
