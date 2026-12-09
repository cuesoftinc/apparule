import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { RunwayEvents } from "./RunwayEvents";
import { scrubSrc } from "./runway-clips";
import {
  EVENT_PICTURES,
  RUNWAY_EVENTS,
  eventPicture,
  eventStill,
} from "./runway-events";

const PUBLIC = join(__dirname, "../../../public");
const file = (url: string) => join(PUBLIC, url);

describe("RunwayEvents", () => {
  it("renders the heading and one stage per show with its details", () => {
    const { container } = render(<RunwayEvents />);
    expect(container.querySelector("#fashion-weeks")).not.toBeNull();
    expect(container.querySelector("h2")?.textContent).toBe(
      "Fashion Weeks and Runways",
    );
    const stages = container.querySelectorAll("[data-event]");
    expect(stages).toHaveLength(RUNWAY_EVENTS.length);
    RUNWAY_EVENTS.forEach((event, i) => {
      const text = stages[i].textContent ?? "";
      for (const part of [event.name, event.city, event.designer, event.look])
        expect(text).toContain(part);
    });
  });

  it("gives every show four pictures, a still and a first-frame poster", () => {
    const { container } = render(<RunwayEvents />);
    for (const event of RUNWAY_EVENTS) {
      const stage = container.querySelector(`[data-event="${event.id}"]`)!;
      expect(stage.querySelectorAll("figure")).toHaveLength(
        EVENT_PICTURES.length,
      );
      expect(
        stage.querySelector("[data-event-still]")?.getAttribute("src"),
      ).toBe(eventStill(event.id));
      expect(
        stage.querySelector("[data-scene-poster]")?.getAttribute("src"),
      ).toBe(event.clip.poster);
    }
  });

  it("has every file on disk, in both containers and sizes", () => {
    for (const event of RUNWAY_EVENTS) {
      expect(existsSync(file(event.clip.poster))).toBe(true);
      expect(existsSync(file(eventStill(event.id)))).toBe(true);
      for (const kind of EVENT_PICTURES)
        expect(existsSync(file(eventPicture(event.id, kind.kind)))).toBe(true);
      for (const small of [true, false])
        for (const webm of [true, false])
          expect(existsSync(file(scrubSrc(event.clip, small, webm)))).toBe(
            true,
          );
    }
  });

  it("lists every file of every show in the licence table", () => {
    const licence = readFileSync(
      file("/landing/events/ASSET-LICENSES.md"),
      "utf8",
    );
    for (const event of RUNWAY_EVENTS) {
      for (const kind of EVENT_PICTURES)
        expect(licence).toContain(`${event.id}-${kind.kind}.avif`);
      expect(licence).toContain(`${event.id}-still.avif`);
      if (event.clip.dir === "/landing/events")
        for (const small of [true, false])
          for (const webm of [true, false])
            expect(licence).toContain(
              scrubSrc(event.clip, small, webm).split("/").pop(),
            );
    }
  });

  it("keeps the slot one shape for every show", () => {
    expect(new Set(RUNWAY_EVENTS.map((e) => e.clip.aspect)).size).toBe(1);
  });
});
