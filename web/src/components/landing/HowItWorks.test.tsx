import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { HowItWorks } from "./HowItWorks";
import { HOW_PHONES } from "./landing-clips";
import { STEPS } from "./landing-content";

// How It Works (the 8 Dec layout): five step cards on one grid, then the five
// screens of the steps in step order, each its own recording in a phone, in
// a strip under the cards; no step text is ever dimmed.

describe("How It Works", () => {
  it("has five steps and five clips in step order, each with its own screen", () => {
    expect(STEPS).toHaveLength(5);
    expect(HOW_PHONES).toHaveLength(STEPS.length);
    expect(HOW_PHONES.map((c) => c.id)).toEqual([
      "capture",
      "measurements",
      "body",
      "try-on",
      "request",
    ]);
    let read = 0;
    for (const clip of HOW_PHONES) {
      read += 1;
      expect(clip.stage, clip.alt).not.toBe("pending");
      expect(clip.device).toBe("iphone");
    }
    expect(read).toBe(5);
    const screens = HOW_PHONES.map((c) =>
      c.stage === "picture" ? c.picture : c.id,
    );
    expect(new Set(screens).size).toBe(5);
  });

  it("renders five step cards on the steps grid, then the phone strip with one device per step", () => {
    const { container } = render(<HowItWorks />);
    const how = container.querySelector("#how-it-works") as HTMLElement;
    const grid = how.querySelector<HTMLElement>("ol[data-grid='steps']")!;
    expect(grid.className).toContain("grid-cols-1");
    expect(grid.className).toContain("min-[744px]:grid-cols-6");
    expect(grid.className).toContain("lg:grid-cols-5");
    const steps = grid.querySelectorAll(":scope > li");
    expect(steps).toHaveLength(5);
    steps.forEach((li, index) => {
      expect(li.querySelectorAll("article")).toHaveLength(1);
      expect(li.querySelector("h3")?.textContent).toBe(STEPS[index].title);
      expect(li.querySelector("p")?.textContent).toBe(`Step ${index + 1}`);
    });
    // three then two centred on tablets: the fourth starts on the second track
    expect(steps[3]).toHaveClass("min-[744px]:col-start-2");
    const strip = how.querySelector<HTMLElement>("ul[data-grid='strip']")!;
    expect(
      grid.compareDocumentPosition(strip) & Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    const phones = [...strip.querySelectorAll<HTMLElement>(".ln-live")];
    expect(phones.map((p) => p.dataset.screen)).toEqual(
      HOW_PHONES.map((c) => c.id),
    );
    for (const phone of phones) {
      const device = phone.querySelector<HTMLElement>("[data-device]")!;
      expect(device.dataset.deviceSize).toBe("fluid");
      expect(device.querySelectorAll("[data-recording-screen]")).toHaveLength(
        1,
      );
    }
    expect(how.querySelectorAll("[data-device]")).toHaveLength(5);
  });

  it("is one screen tall in CSS alone, its content centred", () => {
    const { container } = render(<HowItWorks />);
    const how = container.querySelector("#how-it-works")!;
    expect(how).toHaveClass(
      "min-h-screen",
      "supports-[height:100svh]:min-h-svh",
      "justify-center",
    );
  });

  it("never dims a step's text: no opacity utility on any step text", () => {
    const { container } = render(<HowItWorks />);
    const text = container.querySelectorAll(
      "[data-grid='steps'] p, [data-grid='steps'] h3",
    );
    expect(text.length).toBe(15);
    for (const el of text) {
      let node: Element | null = el;
      while (node && !node.matches("[data-grid='steps']")) {
        expect(node.className).not.toMatch(/(^|\s)opacity-/);
        node = node.parentElement;
      }
    }
  });
});
