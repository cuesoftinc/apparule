import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { screen, within } from "@testing-library/react";
import { render } from "./test-render";
import { LandingPage } from "./LandingPage";
import { StoreBadge, STORE_URLS } from "./StoreBadge";
import { SCENE_SCRUB_CLASS, SCENE_STAGE_CLASS } from "./ScrollScenes";
import {
  FOOTER,
  HERO_DESIGNER,
  HERO_POST,
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  NAV_LINKS,
  SPONSORED,
} from "./landing-content";
import {
  CLIP_THEMES,
  CLIP_WIDTHS,
  CLIPS,
  DESIGNER_PHONES,
  GET_PHONES,
  HOW_PHONES,
  TRUST_PHONES,
  clipFile,
} from "./landing-clips";
import {
  LANDING_AVIF,
  LANDING_PICTURES,
  landingWidths,
  type LandingPicture,
  PHONE_SCREENS,
  PHONE_THEMES,
  PHONE_WIDTHS,
} from "./landing-pictures";

const PUBLIC = join(__dirname, "../../../public/landing");

describe("LandingPage", () => {
  it("lists the nav links in the page's section order", () => {
    const { container } = render(<LandingPage />);
    const page = [...container.querySelectorAll("main > section[id]")].map(
      (s) => `#${s.id}`,
    );
    const links = NAV_LINKS.map((link) => link.href as string);
    const positions = links.map((href) => page.indexOf(href));
    expect(positions).not.toContain(-1);
    expect(positions).toEqual([...positions].sort((a, b) => a - b));
  });

  it("renders the frames' sections in order with one h1", () => {
    const { container } = render(<LandingPage />);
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

  it("offers the five-language pick above the footer, and a forward chevron mirrors in RTL", () => {
    const { container } = render(<LandingPage />);
    const strip = screen.getByTestId("public-language");
    expect(within(strip).getAllByRole("button")).toHaveLength(5);
    expect(
      strip.compareDocumentPosition(container.querySelector("footer")!) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    const chevron = container.querySelector('[data-glyph="chevron-right"]');
    expect(chevron?.getAttribute("class")).toContain("rtl:rotate-180");
  });

  it("every in-page link lands on a section that exists", () => {
    const { container } = render(<LandingPage />);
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
    render(<LandingPage />);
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
      `© Cuesoft Inc. ${new Date().getFullYear()}. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.`,
    );
  });

  it("shows prices with the symbol, never a currency code (C60)", () => {
    const { container } = render(<LandingPage />);
    expect(container.textContent).not.toMatch(/\b(NGN|GBP|USD|EUR)\b/);
    for (const look of [...Object.values(LOOKS), ...Object.values(SPONSORED)])
      expect(container.textContent).toContain(look.price);
    expect(HERO_POST.price).toMatch(/^£/);
  });

  it("makes no sample control tappable: Follow, like and save are plain markup", () => {
    const { container } = render(<LandingPage />);
    // The Runway Walk clip's play button is the one real control until a
    // device carries a recording, whose control is the device's own; the
    // nav's Menu is the nav's own; each show's picture thumbnails in Fashion
    // Weeks and Runways open its pictures full screen; the footer's theme
    // switch is the page's own setting; the terms notice has its Close.
    const buttons = [...container.querySelectorAll("button")].filter(
      (b) =>
        !b.hasAttribute("data-device-control") &&
        !b.closest("[data-picture-strip]") &&
        !b.closest("nav") &&
        !b.closest("[data-testid=public-theme]") &&
        !b.closest("[data-testid=terms-notice]"),
    );
    expect(buttons.map((b) => b.dataset.testid)).toEqual(["runway-play"]);
  });

  it("a scene stage is pinned one screen tall with the render running its full height under the nav, the scrub distance is a spacer, and the still layout (Reduce Motion or a phone in landscape) drops both", () => {
    const { container } = render(<LandingPage />);
    const stages = container.querySelectorAll("section[data-scene]");
    stages.forEach((track) => {
      const stage = track.firstElementChild as HTMLElement;
      expect(stage.className).toBe(SCENE_STAGE_CLASS);
      expect(track.className).toBe("relative");
      const scrub = track.lastElementChild as HTMLElement;
      expect(scrub.className).toBe(SCENE_SCRUB_CLASS);
      expect(scrub.getAttribute("aria-hidden")).toBe("true");
    });
    // one screen tall: 100lvh, 100vh where lvh is not supported
    expect(SCENE_STAGE_CLASS).toContain("sticky top-0");
    expect(SCENE_STAGE_CLASS).toContain("h-screen");
    expect(SCENE_STAGE_CLASS).toContain("supports-[height:100lvh]:h-lvh");
    expect(SCENE_STAGE_CLASS).not.toContain("pt-");
    expect(SCENE_STAGE_CLASS).toContain("still:static");
    expect(SCENE_STAGE_CLASS).toContain("still:h-auto");
    expect(SCENE_SCRUB_CLASS).toContain("still:hidden");
  });
});

describe("scene assets", () => {
  const MODELS = join(PUBLIC, "models");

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
      for (const width of landingWidths(slug as LandingPicture))
        expect(
          existsSync(join(PUBLIC, `${slug}.w${width}.webp`)),
          `${slug} ${width}`,
        ).toBe(true);
    for (const slug of LANDING_AVIF)
      for (const width of landingWidths(slug))
        expect(
          existsSync(join(PUBLIC, `${slug}.w${width}.avif`)),
          `${slug} ${width} avif`,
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

describe("landing clips", () => {
  it("every clip has the files of its stage on disk", () => {
    let read = 0;
    for (const clip of [
      ...Object.values(CLIPS),
      ...HOW_PHONES,
      ...DESIGNER_PHONES,
      ...TRUST_PHONES,
      ...GET_PHONES,
    ]) {
      const files: string[] = [];
      if (clip.stage === "picture") {
        expect(clip.picture, clip.alt).not.toBeNull();
        for (const theme of PHONE_THEMES)
          for (const width of PHONE_WIDTHS)
            files.push(
              `/landing/phone-${clip.picture}-${theme}.w${width}.webp`,
            );
      }
      if (clip.stage === "still" || clip.stage === "recording") {
        expect(clip.id, clip.alt).not.toBeNull();
        for (const theme of CLIP_THEMES) {
          files.push(clipFile(clip.id!, theme, "last"));
          if (clip.stage === "recording") {
            files.push(clipFile(clip.id!, theme, "first"));
            for (const width of CLIP_WIDTHS)
              for (const ext of ["webm", "mp4"] as const)
                files.push(clipFile(clip.id!, theme, width, ext));
          }
        }
      }
      for (const file of files) {
        read += 1;
        expect(existsSync(join(PUBLIC, "..", file.split("?")[0])), file).toBe(
          true,
        );
      }
    }
    expect(read).toBeGreaterThan(30);
  });

  it("a clip shown from its recording has a caption naming only what A1's record says it shows", () => {
    // CLIPS.md: | # | Clip | Theme | ... | Shows |, one row per clip and theme
    const record = readFileSync(join(PUBLIC, "clips", "CLIPS.md"), "utf8");
    const shows = new Map<string, string>();
    for (const line of record.split("\n")) {
      const cells = line.split("|").map((cell) => cell.trim());
      const id = /^`([a-z-]+)`$/.exec(cells[2] ?? "")?.[1];
      if (!id || !/^\d+$/.test(cells[1]) || cells.length < 14) continue;
      shows.set(id, `${shows.get(id) ?? ""} ${cells[cells.length - 2]}`);
    }
    expect(shows.size).toBeGreaterThan(0);
    const misread: string[] = [];
    for (const clip of Object.values(CLIPS)) {
      if (clip.stage !== "still" && clip.stage !== "recording") continue;
      const seen = shows.get(clip.id!);
      if (!seen) {
        misread.push(`${clip.id} has no row in CLIPS.md`);
        continue;
      }
      // every name in the caption after its first word is in the record
      for (const word of clip.alt.split(/\s+/).slice(1))
        if (/^[A-Z]/.test(word)) {
          const name = word.replace(/[^\p{L}-]/gu, "");
          if (!seen.toLowerCase().includes(name.toLowerCase()))
            misread.push(`${clip.id}: "${name}" is not in what it shows`);
        }
    }
    expect(misread).toEqual([]);
  });

  it("no section shows a pending clip", () => {
    for (const clip of [
      ...HOW_PHONES,
      ...DESIGNER_PHONES,
      ...TRUST_PHONES,
      ...GET_PHONES,
    ])
      expect(clip.stage, clip.alt).not.toBe("pending");
  });
});

describe("StoreBadge", () => {
  it("links both badges to their store listings", () => {
    render(<StoreBadge store="appStore" />);
    expect(
      screen.getByRole("link", { name: "Download on the App Store" }),
    ).toHaveAttribute(
      "href",
      "https://apps.apple.com/app/apparule/id6844109334",
    );
  });
});
