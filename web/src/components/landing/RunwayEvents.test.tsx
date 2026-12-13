import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fireEvent, render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { RunwayEvents } from "./RunwayEvents";
import { EVENTS_DIR } from "./media";
import { portraitSrc, scrubSrc, wideSrc } from "./runway-clips";
import {
  EVENT_PICTURES,
  RUNWAY_EVENTS,
  eventPicture,
  eventPictureFull,
  eventStill,
  eventWideStill,
} from "./runway-events";

const PUBLIC = join(__dirname, "../../../public");
const file = (url: string) => join(PUBLIC, url);

const MONTHS = [
  "January",
  "February",
  "March",
  "April",
  "May",
  "June",
  "July",
  "August",
  "September",
  "October",
  "November",
  "December",
];

describe("RunwayEvents", () => {
  it("renders the heading and the pinned stage with one layer per real show, in calendar order", () => {
    const { container } = render(<RunwayEvents />);
    expect(container.querySelector("#fashion-weeks")).not.toBeNull();
    expect(container.querySelector("h2")?.textContent).toBe(
      "Fashion Weeks and Runways",
    );
    const layers = container.querySelectorAll("[data-event]");
    expect(layers).toHaveLength(RUNWAY_EVENTS.length);
    const months = RUNWAY_EVENTS.map((e) => MONTHS.indexOf(e.month));
    expect(months.every((m) => m >= 0)).toBe(true);
    expect(months).toEqual([...months].sort((x, y) => x - y));
    // 160 screens' hundredths of scroll per show and 60 more, in the frozen screen height
    const track = container.querySelector<HTMLElement>("[data-track]")!;
    expect(track.style.height).toBe(
      `calc((${RUNWAY_EVENTS.length} * 160 + 60) * var(--ln-lvh))`,
    );
  });

  it("prints only real facts, the streaming line and Remind Me on every show", () => {
    const { container } = render(<RunwayEvents />);
    RUNWAY_EVENTS.forEach((event, i) => {
      const layer = container.querySelectorAll("[data-event]")[i];
      const text = layer.textContent ?? "";
      for (const part of [event.name, event.city, event.month])
        expect(text).toContain(part);
      if (event.venue) expect(text).toContain(event.venue);
      expect(text).toContain(
        `Streaming Exclusively on Apparule · Next Edition ${event.month}`,
      );
      expect(text).not.toContain("Sample show");
      // the month is said once, by the streaming line
      expect(text).not.toContain("Usually");
      expect(text.split(event.month).length - 1).toBe(1);
      expect(
        layer.querySelectorAll("[data-picture-strip] button"),
      ).toHaveLength(EVENT_PICTURES.length);
      expect(layer.querySelector('a[href="#get-the-app"]')?.textContent).toBe(
        "Remind Me",
      );
    });
    expect(
      container.querySelector("[data-testid='fashion-progress']")?.textContent,
    ).toBe(`1 / ${RUNWAY_EVENTS.length}`);
  });

  it("opens a show's pictures full screen with previous, next and close", () => {
    const { container } = render(<RunwayEvents />);
    const first = container.querySelector<HTMLElement>(
      "[data-event] [data-picture-strip] button",
    )!;
    fireEvent.click(first);
    const viewer = document.querySelector("[data-picture-viewer]")!;
    expect(viewer.getAttribute("role")).toBe("dialog");
    expect(viewer.querySelector("[data-picture-count]")?.textContent).toBe(
      `1 / ${EVENT_PICTURES.length}`,
    );
    fireEvent.click(viewer.querySelector('[aria-label="Next picture"]')!);
    expect(viewer.querySelector("[data-picture-count]")?.textContent).toBe(
      `2 / ${EVENT_PICTURES.length}`,
    );
    fireEvent.click(viewer.querySelector('[aria-label="Previous picture"]')!);
    fireEvent.click(viewer.querySelector('[aria-label="Previous picture"]')!);
    expect(viewer.querySelector("[data-picture-count]")?.textContent).toBe(
      `${EVENT_PICTURES.length} / ${EVENT_PICTURES.length}`,
    );
    fireEvent.keyDown(document, { key: "Escape" });
    expect(document.querySelector("[data-picture-viewer]")).toBeNull();
  });

  it("names every file under the media base, portrait and wide, in both containers and sizes", () => {
    for (const event of RUNWAY_EVENTS) {
      const urls = [
        event.clip.poster,
        event.wide.poster,
        eventStill(event.art),
        eventWideStill(event.art),
        ...EVENT_PICTURES.flatMap((kind) => [
          eventPicture(event.art, kind.kind),
          eventPictureFull(event.art, kind.kind),
        ]),
        ...[true, false].flatMap((webm) => [
          ...[400, 700, 1000].map((px) => scrubSrc(event.clip, px, webm)),
          ...[400, 1170].map((px) => scrubSrc(event.clip, px, webm)),
          ...[400, 1170].map((px) =>
            portraitSrc(event.clip, event.wide, px, 0.78, webm),
          ),
          ...[1000, 2000].map((px) => wideSrc(event.wide, px, webm)),
        ]),
      ];
      for (const url of urls)
        expect(url.startsWith(`${EVENTS_DIR}/`)).toBe(true);
    }
  });

  it("keeps the large media out of the repo: only the licence table is under public/landing/events", () => {
    const dir = join(PUBLIC, "landing/events");
    expect(readdirSync(dir)).toEqual(["ASSET-LICENSES.md"]);
  });

  it("lists every file of every show in the licence table, tagged generated", () => {
    const licence = readFileSync(
      file("/landing/events/ASSET-LICENSES.md"),
      "utf8",
    );
    for (const event of RUNWAY_EVENTS) {
      for (const kind of EVENT_PICTURES) {
        expect(licence).toContain(`${event.art}-${kind.kind}.avif`);
        expect(licence).toContain(`${event.art}-${kind.kind}-full.avif`);
      }
      expect(licence).toContain(`${event.art}-still.avif`);
      expect(licence).toContain(`${event.art}-wide-still.avif`);
      expect(licence).toContain(`${event.art}-wide-first.avif`);
      for (const webm of [true, false]) {
        for (const px of [1000, 2000])
          expect(licence).toContain(
            wideSrc(event.wide, px, webm).split("/").pop()?.split("?")[0],
          );
        if (event.clip.dir === "/landing/events")
          for (const px of [400, 700, 1000])
            expect(licence).toContain(
              scrubSrc(event.clip, px, webm).split("/").pop()?.split("?")[0],
            );
      }
    }
    expect(licence).toContain("Generated");
  });

  it("plays the most pixels of a native 1080p walk: the 1080 crop on a phone, the wide 1080 walk on a portrait iPad", () => {
    for (const event of RUNWAY_EVENTS) {
      for (const webm of [true, false]) {
        const phone = portraitSrc(event.clip, event.wide, 1170, 0.52, webm);
        expect(phone).toContain(`${event.clip.id}-1080.`);
        const ipad = portraitSrc(event.clip, event.wide, 1640, 0.78, webm);
        expect(ipad).toContain(`${event.wide.id}-1080.`);
        expect(portraitSrc(event.clip, event.wide, 600, 0.52, webm)).toContain(
          `${event.clip.id}-720.`,
        );
      }
    }
  });
});
