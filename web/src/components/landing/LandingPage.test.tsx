import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { LandingPage } from "./LandingPage";
import { StoreBadge, STORE_URLS } from "./StoreBadge";
import {
  SCENE_CARD_CLASS,
  SCENE_CARD_COLS_CLASS,
  SCENE_CARD_COLS_FLIP_CLASS,
  SCENE_PHOTO_CLASS,
  SCENE_PHOTO_FLIP_CLASS,
  SCENE_SCRUB_CLASS,
  SCENE_STAGE_CLASS,
  SCENE_TEXT_CLASS,
} from "./ScrollScenes";
import {
  FOOTER,
  HERO_DESIGNER,
  HERO_POST,
  LOOKS,
  MARKET_DESIGNER,
  MARKET_POST,
  NAV_LINKS,
  SCENES,
  SPONSORED,
} from "./landing-content";
import {
  CLIP_IDS,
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
  LANDING_PICTURES,
  LANDING_WIDTHS,
  PHONE_SCREENS,
  PHONE_THEMES,
  PHONE_WIDTHS,
} from "./landing-pictures";

const PUBLIC = join(__dirname, "../../../public/landing");

describe("LandingPage", () => {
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

  it("the motion layer adds only attributes: every section has a ground, the page a progress hairline, and nothing is hidden before script sets the mode", () => {
    const { container } = render(<LandingPage />);
    const sections = [...container.querySelectorAll("main > section")];
    expect(sections).toHaveLength(8);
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
      "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.",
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
    // Weeks and Runways open its pictures full screen.
    const buttons = [...container.querySelectorAll("button")].filter(
      (b) =>
        !b.hasAttribute("data-device-control") &&
        !b.closest("[data-picture-strip]") &&
        !b.closest("nav"),
    );
    expect(buttons.map((b) => b.dataset.testid)).toEqual(["runway-play"]);
  });

  it("draws every icon from the Figma set: no library icon, Save is the hanger, rings are solid", () => {
    const { container } = render(<LandingPage />);
    expect(container.querySelectorAll("svg[data-app-icon]")).toHaveLength(0);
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
    const { container } = render(<LandingPage />);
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

  it("renders two scroll scenes with a title and one sentence each, and no chips, stills or scroll labels", () => {
    const { container } = render(<LandingPage />);
    expect(SCENES.map((scene) => scene.id)).toEqual(["garment", "body"]);
    const stages = container.querySelectorAll("section[data-scene]");
    expect(stages).toHaveLength(2);
    SCENES.forEach((scene, index) => {
      const stage = stages[index] as HTMLElement;
      expect(
        within(stage).getByRole("heading", { name: scene.title }),
      ).toBeTruthy();
      expect(within(stage).getAllByRole("img")).toHaveLength(1);
      expect(stage.querySelector("canvas")).not.toBeNull();
      expect(stage.querySelector("img")).toBeNull();
      expect(stage.querySelector("picture, video")).toBeNull();
      expect(stage).toHaveTextContent(scene.description);
    });
    expect(container.textContent).not.toMatch(
      /Scroll \d+%|Scene \d|Scene Rules/,
    );
  });

  it("a scene card stacks photo over text up to 1023 px, then puts the text beside a bigger photo", () => {
    const { container } = render(<LandingPage />);
    const stages = container.querySelectorAll("section[data-scene]");
    stages.forEach((stage, index) => {
      const card = stage.querySelector("canvas")!.parentElement!.parentElement!;
      const cols =
        index === 1 ? SCENE_CARD_COLS_FLIP_CLASS : SCENE_CARD_COLS_CLASS;
      expect(card.className).toBe(`${SCENE_CARD_CLASS} ${cols}`);
      const photo = stage.querySelector("canvas")!.parentElement!;
      const flip = index === 1 ? ` ${SCENE_PHOTO_FLIP_CLASS}` : "";
      expect(photo.className).toBe(`${SCENE_PHOTO_CLASS}${flip}`);
      expect(photo.nextElementSibling!.className).toBe(SCENE_TEXT_CLASS);
    });
    // Two columns start at 1024, never at 744: the photo (58% of the card) and a text column of at most 28rem.
    expect(SCENE_CARD_COLS_CLASS).toBe(
      "min-[1024px]:grid-cols-[var(--scene-photo)_minmax(0,28rem)]",
    );
    expect(SCENE_CARD_COLS_FLIP_CLASS).toBe(
      "min-[1024px]:grid-cols-[minmax(0,28rem)_var(--scene-photo)]",
    );
    expect(SCENE_CARD_CLASS).toContain("min-[1024px]:[--scene-photo:min(58%,");
    expect(SCENE_CARD_CLASS).not.toMatch(/min-\[744px\]:grid-cols/);
    expect(SCENE_CARD_CLASS).not.toContain("grid-cols-[");
    expect(SCENE_PHOTO_FLIP_CLASS).toBe("min-[1024px]:order-2");
    // The stacked photo keeps the master's 520:512 ratio and never outgrows the room under the pinned stage.
    expect(SCENE_PHOTO_CLASS).toContain("min-[744px]:aspect-[520/512]");
    expect(SCENE_PHOTO_CLASS).toContain(
      "min-[744px]:w-[min(100%,calc((100svh-var(--landing-nav-h)-16rem)*520/512))]",
    );
    expect(SCENE_PHOTO_CLASS).toContain("min-[1024px]:w-full");
  });

  it("a scene stage is pinned one screen tall with the card centred under the nav, the scrub distance is a spacer, and Reduced Motion drops both", () => {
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
    // one screen tall: 100svh, 100vh where svh is not supported
    expect(SCENE_STAGE_CLASS).toContain("sticky top-0");
    expect(SCENE_STAGE_CLASS).toContain("h-screen");
    expect(SCENE_STAGE_CLASS).toContain("supports-[height:100svh]:h-svh");
    expect(SCENE_STAGE_CLASS).toContain("pt-(--landing-nav-h)");
    expect(SCENE_STAGE_CLASS).toContain("motion-reduce:static");
    expect(SCENE_STAGE_CLASS).toContain("motion-reduce:h-auto");
    expect(SCENE_SCRUB_CLASS).toContain("motion-reduce:hidden");
  });

  it("How It Works carries its five steps and only app screens, no scene stills", () => {
    const { container } = render(<LandingPage />);
    const how = container.querySelector("#how-it-works") as HTMLElement;
    expect(how.querySelectorAll("ol > li")).toHaveLength(5);
    for (const img of how.querySelectorAll("img"))
      expect(img.getAttribute("src") ?? "").toMatch(
        /^\/landing\/(phone-|clips\/)/,
      );
  });

  it("Get the App reads the two phones, then the header, then the badges", () => {
    const { container } = render(<LandingPage />);
    const get = container.querySelector("#get-the-app") as HTMLElement;
    const faces = get.querySelector("[data-grid='faces']")!;
    const header = get.querySelector("[data-header='centred']")!;
    const devices = [...get.querySelectorAll<HTMLElement>("[data-device]")];
    expect(devices.map((d) => d.dataset.deviceKind)).toEqual([
      "iphone",
      "android",
    ]);
    expect(faces.querySelectorAll("[data-device]")).toHaveLength(2);
    expect(GET_PHONES.map((clip) => clip.id)).toEqual([
      "reels-ios",
      "feed-android",
    ]);
    const follows = (a: Node, b: Node) =>
      Boolean(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING);
    expect(header).not.toBeNull();
    expect(follows(faces, header)).toBe(true);
    const inGet = within(get);
    const badges = [
      ...inGet.queryAllByRole("img", { name: /App Store|Google Play/ }),
      ...inGet.queryAllByRole("link", { name: /App Store|Google Play/ }),
    ];
    expect(badges).toHaveLength(2);
    for (const badge of badges) expect(follows(header, badge)).toBe(true);
  });

  it("every home section but the footer is at least one screen tall: min-h-screen with the svh override, content centred, and the footer keeps its natural height", () => {
    const { container } = render(<LandingPage />);
    const sections = [...container.querySelectorAll("main > section")];
    // Hero, Marketplace, How It Works, scenes, For Designers, Fashion Weeks and Runways, Trust, Get the App
    expect(sections).toHaveLength(8);
    for (const section of sections) {
      const classes = section.className.split(/\s+/);
      expect(classes, section.id).toContain("min-h-screen");
      expect(classes, section.id).toContain(
        "supports-[height:100svh]:min-h-svh",
      );
      expect(classes, section.id).toContain("justify-center");
    }
    const footer = screen.getByRole("contentinfo");
    expect(footer.className).not.toMatch(/min-h-/);
    expect(footer.closest("main")).toBeNull();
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
      ...Object.values(LOOKS).map((l) => l.picture),
      ...Object.values(SPONSORED).map((l) => l.picture),
    ];
    expect(new Set(photos).size).toBe(photos.length);
    const phones = [
      ...HOW_PHONES,
      ...DESIGNER_PHONES,
      ...TRUST_PHONES,
      ...GET_PHONES,
    ];
    // each screen once: by its Figma picture while it has one, else by its clip
    const screens = phones.map((p) => p.picture ?? p.id);
    expect(new Set(screens).size).toBe(screens.length);
    for (const phone of phones) expect(phone.alt.length).toBeGreaterThan(20);
  });

  it("every phone screen picture is shown by a device: none is left unused", () => {
    const shown = new Set(
      [...HOW_PHONES, ...DESIGNER_PHONES, ...TRUST_PHONES, ...GET_PHONES]
        .filter((clip) => clip.stage === "picture")
        .map((clip) => clip.picture),
    );
    expect([...PHONE_SCREENS].sort()).toEqual([...shown].sort());
  });

  it("the Figma pictures are in the page: no picture file is left unused", () => {
    const { container } = render(<LandingPage />);
    const html = container.innerHTML;
    // the mock Reels and live screens use these outside the landing
    const outside = new Set([
      "look-kaftan",
      "gele-portrait",
      "look-red-carpet",
    ]);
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

describe("landing clips", () => {
  it("lists the ten clips of the spec once each, every one with its alt text", () => {
    expect(Object.keys(CLIPS)).toEqual([...CLIP_IDS]);
    for (const id of CLIP_IDS) {
      expect(CLIPS[id].id).toBe(id);
      expect(CLIPS[id].alt.length, id).toBeGreaterThan(20);
      expect(CLIPS[id].seconds, id).toBeGreaterThan(0);
    }
    expect(CLIPS["feed-android"].device).toBe("android");
  });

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
        expect(existsSync(join(PUBLIC, "..", file)), file).toBe(true);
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
  it("is a picture, not a control, until the store listing URL is set", () => {
    expect(STORE_URLS.appStore).toBeNull();
    render(<StoreBadge store="appStore" />);
    expect(
      screen.getByRole("img", { name: "Download on the App Store" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("link")).toBeNull();
  });
});
