import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { LandingPage } from "./LandingPage";
import { RUNWAY_SCENE_CLIP } from "./runway-clips";
import {
  POSTER_BANDS,
  POSTER_FRAMES,
  POSTER_THEMES,
  SCENES_BLOCK_CLASS,
  SCENE_ASPECT_POSTER,
  SCENE_ASPECT_VIDEO,
  SCENE_CANVAS_CLASS,
  SCENE_GRID_CLASS,
  SCENE_GRID_FLIP,
  SCENE_LEAD_CLASS,
  SCENE_SPAN_CLASS,
  SCENE_SCRUB_CLASS,
  SCENE_STAGE_CLASS,
  SCENE_TEXT_CLASS,
  SCENE_TITLE_CLASS,
  SCENE_TRACK_CLASS,
  SCENE_TRACK_FIRST,
  SCENE_TRACK_NEXT,
  sceneTrackClass,
  posterFile,
  type PosterBand,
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

  it("the motion layer adds only attributes: every section sits on the ground or the tint band, no progress hairline or glow, and nothing is hidden before script sets the mode", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const sections = [...container.querySelectorAll("main > section")].filter(
      (s) => s.id !== "fashion-weeks",
    );
    for (const section of sections) {
      expect(section, section.id).toHaveAttribute("data-section");
      expect(section.className, section.id).toMatch(
        section.id === "get-the-app"
          ? /\bbg-ln-accent-tint\b/
          : /\bbg-ln-ground\b/,
      );
    }
    expect(
      container.querySelectorAll(
        ".ln-progress, [data-progress], .ln-glow, .ln-backdrop",
      ),
    ).toHaveLength(0);
    expect(container.querySelectorAll("[data-reveal]").length).toBeGreaterThan(
      25,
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
    // the C39 line word for word, both Cuesoft Inc. links to cuesoft.io
    const legal = footer.querySelector("[data-footer-legal]");
    expect(legal?.textContent).toBe(
      "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.",
    );
    const company = within(legal as HTMLElement).getAllByRole("link", {
      name: "Cuesoft Inc.",
    });
    expect(company.map((a) => a.getAttribute("href"))).toEqual([
      "https://cuesoft.io",
      "https://cuesoft.io",
    ]);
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
    // The Runway Walk clip's play button is the one real control until a
    // device carries a recording, whose control is the device's own; the
    // nav's Menu is the nav's own.
    const buttons = [...container.querySelectorAll("button")].filter(
      (b) => !b.hasAttribute("data-device-control") && !b.closest("nav"),
    );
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

  it("renders three scenes with a title and one sentence each, the finished poster before script runs, and no canvas, chips or status text", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(SCENES.map((scene) => scene.id)).toEqual([
      "garment",
      "body",
      "runway",
    ]);
    const tracks = container.querySelectorAll("section[data-scene]");
    expect(tracks).toHaveLength(3);
    SCENES.forEach((scene, index) => {
      const track = tracks[index] as HTMLElement;
      expect(track.dataset.track).toBe(`scene-${scene.id}`);
      const stage = track.querySelector<HTMLElement>("[data-stage]")!;
      expect(stage.dataset.stage).toBe(`scene-${scene.id}`);
      expect(
        within(track).getByRole("heading", { name: scene.title }),
      ).toBeTruthy();
      expect(track).toHaveTextContent(scene.description);
      expect(within(track).getByRole("img").getAttribute("aria-label")).toBe(
        scene.description,
      );
      const posters = [...track.querySelectorAll("img")];
      // the runway's one poster is its clip's first frame; the others have one per theme
      expect(posters.map((img) => img.dataset.scenePoster)).toEqual(
        scene.id === "runway" ? ["end"] : ["end", "end"],
      );
      if (scene.id === "runway")
        expect(posters[0].getAttribute("src")).toBe(
          "/landing/runway/runway-scrub-first.avif",
        );
      for (const img of posters) {
        expect(img.getAttribute("loading")).toBe("lazy");
        expect(img.getAttribute("alt")).toBe("");
      }
      expect(
        [...track.querySelectorAll("picture")].map((p) =>
          p.getAttribute("data-ln-theme"),
        ),
      ).toEqual(scene.id === "runway" ? [] : ["light", "dark"]);
      expect(track.querySelector("canvas")).toBeNull();
      expect(track.querySelector("video")).toBeNull();
      expect(track).not.toHaveTextContent(/Loading|cannot draw/);
    });
    expect(container.textContent).not.toMatch(
      /Scroll \d+%|Scene \d|Scene Rules/,
    );
  });

  it("frames each scene as the site's own card: a rounded picture slot and the text beside it from 744, under it on phones, Scene 2 mirrored", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const block = container.querySelector<HTMLElement>("[data-scenes]")!;
    expect(block.className).toBe(SCENES_BLOCK_CLASS);
    const tracks = container.querySelectorAll("section[data-scene]");
    tracks.forEach((track, index) => {
      expect(track.parentElement).toBe(block);
      expect(track.className).toBe(sceneTrackClass(SCENES[index].id, index));
      const stage = track.querySelector<HTMLElement>("[data-stage]")!;
      expect(stage.className).toBe(SCENE_STAGE_CLASS);
      const card = stage.firstElementChild as HTMLElement;
      expect(card.className).toBe(
        index === 1
          ? `${SCENE_GRID_CLASS} ${SCENE_GRID_FLIP}`
          : SCENE_GRID_CLASS,
      );
      const box = card.querySelector<HTMLElement>("[data-scene-canvas]")!;
      expect(box.className).toBe(SCENE_CANVAS_CLASS);
      expect(box.dataset.poster).toBe("end");
      const span = box.parentElement!;
      expect(span.parentElement).toBe(card);
      expect(span.hasAttribute("data-centred")).toBe(true);
      expect(span.className).toBe(SCENE_SPAN_CLASS);
      const text = card.querySelector<HTMLElement>("[data-scene-text]")!;
      expect(text.className).toBe(SCENE_TEXT_CLASS);
      expect(text.querySelector("h3")!.className).toContain(SCENE_TITLE_CLASS);
      expect(text.querySelector("p")!.className).toContain(SCENE_LEAD_CLASS);
    });
    // a scene scrolls at the page's pace: the stage plus 70svh of scrub, never a short snap
    expect(SCENE_TRACK_CLASS).toBe("relative");
    // the stage is the card's own height, then 70svh of scrub in a spacer that Reduce Motion drops
    expect(SCENE_SCRUB_CLASS).toBe("motion-safe:h-[70svh]");
    for (const track of Array.from(tracks)) {
      const spacer = track.lastElementChild as HTMLElement;
      expect(spacer.className).toBe(SCENE_SCRUB_CLASS);
      expect(spacer.getAttribute("aria-hidden")).toBe("true");
      expect(spacer.previousElementSibling).toBe(
        track.querySelector("[data-stage]"),
      );
    }
    expect(SCENE_STAGE_CLASS).toContain(
      "sticky top-[calc(var(--landing-nav-h)",
    );
    expect(SCENE_STAGE_CLASS).toContain("(var(--sc-stage)_-_var(--sc-card))");
    expect(SCENE_STAGE_CLASS).not.toMatch(/\bh-\[/);
    expect(SCENE_STAGE_CLASS).toContain("motion-reduce:static");
    expect(SCENE_TRACK_FIRST).toBe("mt-(--ln-header-gap)");
    expect(SCENE_TRACK_NEXT).toBe("mt-(--ln-block-gap)");
    // the track is a size container, so the stage reads the card's width as 100cqw
    expect(sceneTrackClass("body", 1)).toContain(
      "[container-type:inline-size]",
    );
    expect(sceneTrackClass("body", 1)).not.toContain("--sc-e");
    // the slot keeps its band's poster shape: 722 × 902, 928 × 1160, 1380 × 1480
    expect(SCENE_ASPECT_POSTER).toContain("[--sc-aspect:0.800443]");
    expect(SCENE_ASPECT_POSTER).toContain("min-[744px]:[--sc-aspect:0.8]");
    expect(SCENE_ASPECT_POSTER).toContain(
      "min-[1180px]:[--sc-aspect:0.932432]",
    );
    // the runway slot is the clip's own 9:16 at every width
    expect(720 / 1280).toBeCloseTo(0.5625, 5);
    expect(SCENE_ASPECT_VIDEO.match(/\[--sc-aspect:0\.5625\]/g)).toHaveLength(
      3,
    );
    expect(sceneTrackClass("runway", 2)).toContain(SCENE_ASPECT_VIDEO);
    expect(sceneTrackClass("garment", 0)).toContain(SCENE_ASPECT_POSTER);
    expect(sceneTrackClass("garment", 0)).toContain(SCENE_TRACK_FIRST);
    expect(sceneTrackClass("body", 1)).toContain(SCENE_TRACK_NEXT);
    expect(722 / 902).toBeCloseTo(0.800443, 5);
    expect(928 / 1160).toBeCloseTo(0.8, 5);
    expect(1380 / 1480).toBeCloseTo(0.932432, 5);
    expect(SCENE_CANVAS_CLASS).toContain("aspect-(--sc-aspect)");
    // the slot's share of the card: Figma's 668 of 1152 from 1180
    expect(sceneTrackClass("garment", 0)).toContain(
      "min-[1180px]:[--sc-frac:0.58]",
    );
    expect(668 / 1152).toBeCloseTo(0.58, 2);
    // framed like the site's other pictures: the card radius and hairline on the card, a rounded slot on the page ground
    expect(SCENE_GRID_CLASS).toContain("rounded-(--ln-radius-card)");
    expect(SCENE_GRID_CLASS).toContain("border-ln-line");
    expect(SCENE_GRID_CLASS).toContain("bg-ln-raised");
    expect(SCENE_CANVAS_CLASS).toContain("rounded-2xl");
    expect(SCENE_CANVAS_CLASS).toContain("bg-ln-ground");
    expect(SCENE_CANVAS_CLASS).not.toContain("mask-image");
    expect(SCENE_TITLE_CLASS).toContain("text-balance");
    expect(SCENE_LEAD_CLASS).toContain("text-pretty");
    // nothing else on the stage is boxed
    for (const cls of [
      SCENES_BLOCK_CLASS,
      sceneTrackClass("runway", 2),
      SCENE_STAGE_CLASS,
      SCENE_SPAN_CLASS,
      SCENE_TEXT_CLASS,
    ])
      expect(cls).not.toMatch(/\b(border|bg-|rounded|shadow|ring)/);
  });

  it("How It Works carries its five steps and only app screens, no scene stills", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const how = container.querySelector("#how-it-works") as HTMLElement;
    expect(how.querySelectorAll("ol > li")).toHaveLength(5);
    for (const img of how.querySelectorAll("img"))
      expect(img.getAttribute("src") ?? "").toMatch(
        /^\/landing\/(phone-|clips\/)/,
      );
  });

  it("Get the App reads header, badges, then the iPhone and the Android, with Page Dots", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    const get = container.querySelector("#get-the-app") as HTMLElement;
    const header = get.querySelector("header[data-header='centred']")!;
    const badges = get.querySelector("[data-get-badges]")!;
    const devices = [...get.querySelectorAll<HTMLElement>("[data-device]")];
    expect(header).not.toBeNull();
    expect(badges).not.toBeNull();
    expect(devices.map((d) => d.dataset.deviceKind)).toEqual([
      "iphone",
      "android",
    ]);
    const follows = (a: Node, b: Node) =>
      Boolean(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING);
    expect(follows(header, badges)).toBe(true);
    expect(follows(badges, devices[0])).toBe(true);
    expect(within(badges as HTMLElement).getAllByRole("img")).toHaveLength(2);
    // the iPhone's Reels and the Android's feed, each on its clip's stage
    expect(GET_PHONES.map((clip) => clip.id)).toEqual([
      "reels-ios",
      "feed-android",
    ]);
    for (const [i, clip] of GET_PHONES.entries())
      expect(
        devices[i].querySelector("[data-recording-screen]"),
      ).toHaveAttribute("data-recording-screen", clip.stage);
    // one dot per device, the first lit; display only
    const dots = get.querySelector<HTMLElement>("[data-page-dots]")!;
    expect(dots).toHaveAttribute("aria-hidden", "true");
    expect(dots.querySelectorAll("[data-page-dot]")).toHaveLength(2);
    expect(dots.querySelector("[data-page-dot='on']")).toBe(
      dots.firstElementChild,
    );
    expect(dots.querySelector("a, button, [tabindex]")).toBeNull();
  });
});

describe("See It First posters", () => {
  const SCENES_DIR = join(PUBLIC, "scenes");
  const bands = Object.keys(POSTER_BANDS) as PosterBand[];
  // the runway scene plays a video: its one poster is the clip's first frame
  const POSTERED = SCENES.filter((scene) => scene.id !== "runway");

  it("every posted scene has a start and a finished poster per theme and band, AVIF of 150 KB or less at twice its band's canvas box", () => {
    let read = 0;
    for (const scene of POSTERED)
      for (const frame of POSTER_FRAMES)
        for (const theme of POSTER_THEMES)
          for (const band of bands) {
            const file = join(
              PUBLIC,
              posterFile(scene.id, frame, theme, band).replace(
                /^\/landing\//,
                "",
              ),
            );
            expect(existsSync(file), file).toBe(true);
            const bytes = readFileSync(file);
            expect(bytes.subarray(4, 12).toString("latin1"), file).toBe(
              "ftypavif",
            );
            expect(bytes.length, file).toBeLessThanOrEqual(150 * 1024);
            // twice the band's canvas box, in its shape
            const ispe = bytes.indexOf("ispe", 0, "latin1");
            expect(ispe, file).toBeGreaterThan(0);
            expect(
              [bytes.readUInt32BE(ispe + 8), bytes.readUInt32BE(ispe + 12)],
              file,
            ).toEqual([POSTER_BANDS[band].width, POSTER_BANDS[band].height]);
            read += 1;
          }
    expect(read).toBe(24);
  });

  it("the runway scene's poster is its clip's first frame, an AVIF on disk", () => {
    const file = join(
      PUBLIC,
      RUNWAY_SCENE_CLIP.poster.replace(/^\/landing\//, ""),
    );
    expect(existsSync(file), file).toBe(true);
    expect(readFileSync(file).subarray(4, 12).toString("latin1")).toBe(
      "ftypavif",
    );
  });

  it("the posters folder holds only the posters", () => {
    const expected = new Set(
      POSTERED.flatMap((scene) =>
        POSTER_FRAMES.flatMap((frame) =>
          POSTER_THEMES.flatMap((theme) =>
            bands.map((band) =>
              posterFile(scene.id, frame, theme, band).split("/").pop(),
            ),
          ),
        ),
      ),
    );
    const found = readdirSync(SCENES_DIR).filter((f) => f.endsWith(".avif"));
    expect(found.length).toBeGreaterThan(0);
    expect(found.filter((f) => !expected.has(f))).toEqual([]);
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
    const { container } = render(<LandingPage today="2026-12-06" />);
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
