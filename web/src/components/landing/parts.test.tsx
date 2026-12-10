import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { render } from "@testing-library/react";
import {
  HERO_DESIGNER,
  HERO_POST,
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
} from "./landing-content";
import { GLYPHS } from "./landing-glyphs";
import { TYPE } from "./landing-type";
import { DesignerCard, FeedPost, LookCard } from "./cards";
import { LandingIcon } from "./parts";

// The landing cards are hand drawn from the in-app redesigns: these tests pin
// the small details (icons, ring, type roles, truncation) to the Figma masters.

const SIZES = "100px";
const glyphsOf = (container: HTMLElement) =>
  [...container.querySelectorAll("svg[data-glyph]")].map((svg) =>
    svg.getAttribute("data-glyph"),
  );

describe("landing cards: icons", () => {
  it("a feed post draws the Figma action set: Save is the hanger, the menu is the two bars", () => {
    const { container } = render(<FeedPost post={MARKET_POST} sizes={SIZES} />);
    expect(glyphsOf(container)).toEqual([
      "menu",
      "heart",
      "comment",
      "repost",
      "share",
      "hanger",
      "check-14",
    ]);
  });

  it("the Save glyph is the hanger, never a bookmark, whatever the content names", () => {
    const { container } = render(<LandingIcon name="bookmark" />);
    expect(glyphsOf(container)).toEqual(["hanger"]);
    expect(GLYPHS).not.toHaveProperty("bookmark");
  });

  it("every icon is the Figma drawing: 24 px box, 1.75 px stroke, round caps, no library icon", () => {
    const { container } = render(<FeedPost post={MARKET_POST} sizes={SIZES} />);
    for (const svg of container.querySelectorAll("svg[data-glyph]")) {
      expect(svg.getAttribute("stroke-width")).toBe("1.75");
      expect(svg.getAttribute("stroke-linecap")).toBe("round");
      expect(svg.getAttribute("class")).not.toContain("lucide");
    }
    const sources = ["parts.tsx", "Hero.tsx", "Trust.tsx"].map((file) =>
      readFileSync(join(__dirname, file), "utf8"),
    );
    for (const source of sources) expect(source).not.toContain("lucide-react");
  });
});

describe("landing cards: story ring", () => {
  it("is a separate 2 px solid ring, 32 px across, around a 24 px photo (2 px clear gap)", () => {
    const { container } = render(<FeedPost post={MARKET_POST} sizes={SIZES} />);
    const ring = container.querySelector<HTMLElement>("[data-story-ring]")!;
    expect(ring.className).toContain("size-8");
    expect(ring.className).toContain("border-2");
    expect(ring.className).toContain("border-solid");
    expect(ring.className).toContain("border-ln-accent");
    expect(ring.className).not.toContain("dashed");
    const photo = ring.firstElementChild as HTMLElement;
    expect(photo.className).toContain("size-6");
    expect(photo.className).toContain("border-ln-line");
    expect(photo.className).toContain("rounded-full");
  });

  it("sits in a 44 px target and names its photo", () => {
    const { container } = render(<FeedPost post={MARKET_POST} sizes={SIZES} />);
    const ring = container.querySelector("[data-story-ring]")!;
    expect(ring.parentElement!.className).toContain("size-11");
    expect(ring.querySelector("img")!.getAttribute("alt")).toBe(
      `Photo of ${MARKET_POST.designer}`,
    );
  });
});

describe("landing cards: type roles", () => {
  it("fonts per role follow the Figma text styles", () => {
    const display = "font-ln-display";
    const body = "font-ln-body";
    expect(TYPE.name).toContain(display);
    expect(TYPE.name).toContain("font-bold");
    expect(TYPE.price).toContain(display);
    expect(TYPE.price).toContain("font-bold");
    expect(TYPE.count).toContain(display);
    expect(TYPE.count).toContain("font-medium");
    expect(TYPE.money).toContain(display);
    expect(TYPE.money).toContain("font-medium");
    expect(TYPE.bodyStrong).toContain(body);
    expect(TYPE.bodyStrong).toContain("font-semibold");
    expect(TYPE.cardCaption).toContain(body);
    expect(TYPE.label).toContain(body);
    expect(TYPE.label).toContain("font-semibold");
  });

  it("counts and the price use tabular figures", () => {
    expect(TYPE.count).toContain("tabular-nums");
    expect(TYPE.price).toContain("tabular-nums");
    const { container } = render(<FeedPost post={MARKET_POST} sizes={SIZES} />);
    for (const count of [
      MARKET_POST.likes,
      MARKET_POST.comments,
      MARKET_POST.reposts,
      MARKET_POST.shares,
    ]) {
      const span = [...container.querySelectorAll("span")].find(
        (s) => s.textContent === count && s.children.length === 0,
      )!;
      expect(span.className, count).toContain("tabular-nums");
      expect(span.className, count).toContain("font-ln-display");
    }
    const price = [...container.querySelectorAll("span")].find(
      (s) => s.textContent === MARKET_POST.price,
    )!;
    expect(price.className).toContain("tabular-nums");
  });

  it("all four counts are drawn, as in the Feed Post master", () => {
    for (const post of [HERO_POST, MARKET_POST]) {
      expect(post.reposts).toBeTruthy();
      expect(post.shares).toBeTruthy();
    }
  });
});

describe("landing cards: accessible names and truncation", () => {
  it("the sample's controls are hidden from assistive tech, its pictures are named", () => {
    const { container } = render(<FeedPost post={MARKET_POST} sizes={SIZES} />);
    const actions = container.querySelector("div[aria-hidden='true']")!;
    expect(actions.textContent).toContain(MARKET_POST.likes);
    expect(container.querySelector("button")).toBeNull();
    for (const img of container.querySelectorAll("img"))
      expect(img.getAttribute("alt")!.length).toBeGreaterThan(5);
  });

  it("every text line of the designer and look cards truncates", () => {
    const designer = render(
      <DesignerCard designer={HERO_DESIGNER} sizes={SIZES} />,
    ).container;
    const look = render(
      <LookCard look={LOOKS.ankara} sizes={SIZES} />,
    ).container;
    // name, role or designer line, and (designer only) the followers line
    for (const [card, count] of [
      [designer, 3],
      [look, 2],
    ] as const) {
      const lines = [...card.querySelectorAll("h3, p")].slice(0, count);
      expect(lines).toHaveLength(count);
      for (const line of lines) {
        expect(line.className).toContain("truncate");
        expect(line.className).toContain("w-full");
      }
    }
  });

  it("the designer card names in the app's Name style over city and speciality", () => {
    const { container } = render(
      <DesignerCard designer={MARKET_DESIGNER} sizes={SIZES} />,
    );
    const name = container.querySelector("h3")!;
    expect(name.className).toContain("font-ln-display");
    expect(name.className).toContain("font-bold");
    expect(container.textContent).toContain("Abuja · Ankara and aso oke");
  });

  it("the designer card's Follow is the 32 px display chip, with no tap target around it", () => {
    const { container } = render(
      <DesignerCard designer={MARKET_DESIGNER} sizes={SIZES} />,
    );
    const chip = [...container.querySelectorAll("span")]
      .filter((s) => s.textContent === "Follow")
      .at(-1)!;
    expect(chip.className).toContain("h-8");
    expect(chip.parentElement!.className).not.toContain("h-11");
  });

  it("look and designer cards share one text block: title, caption, then the pair", () => {
    const blocks = [
      render(<LookCard look={LOOKS.kaftan} sizes={SIZES} />).container,
      render(<DesignerCard designer={MARKET_DESIGNER} sizes={SIZES} />)
        .container,
    ].map((c) => c.querySelector("[data-fit]")!);
    for (const block of blocks) {
      const kids = [...block.children];
      expect(kids.map((k) => k.tagName)).toEqual(["H3", "P", "DIV"]);
      // the caption's two parts can each take a line on a narrow card
      expect(kids[1].querySelectorAll("span")).toHaveLength(3);
      expect(kids[2].children).toHaveLength(2);
    }
    expect(blocks[0].className).toBe(blocks[1].className);
  });
});

// A section header takes the page's own lead measure (900 px, LEAD_MEASURE):
// no section wraps it in a narrower box, which leaves a short title and lead
// beside half a row of empty space (the Developers and Self-Host headers did).
describe("section headers", () => {
  it("are never wrapped in a fixed-width box", () => {
    const files = [
      "ForDesigners.tsx",
      "GetTheApp.tsx",
      "HowItWorks.tsx",
      "Marketplace.tsx",
      "ScrollScenes.tsx",
      "Trust.tsx",
      "open-source/CommunitySection.tsx",
      "open-source/DevelopersSection.tsx",
      "open-source/FaqSection.tsx",
      "open-source/SelfHostSection.tsx",
    ];
    const capped = files.filter((file) =>
      /className="[^"]*max-w-\[\d+px\][^"]*"[^<>]*>\s*<SectionHeader/.test(
        readFileSync(join(__dirname, file), "utf8"),
      ),
    );
    expect(capped).toEqual([]);
  });
});
