import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { HowItWorks, STEP_CLIPS, screenOf } from "./HowItWorks";
import { HOW_PHONES } from "./landing-clips";
import { STEPS } from "./landing-content";

// How It Works (spec C85 P4): five steps, five clips in step order, one
// sticky device holding every step screen that exists, and no step text ever
// dimmed.

describe("How It Works", () => {
  it("has one clip per step, five of each, and shows every one that exists", () => {
    expect(STEPS).toHaveLength(5);
    expect(STEP_CLIPS).toHaveLength(STEPS.length);
    expect(STEP_CLIPS.map((c) => c.id)).toEqual([
      "capture",
      "measurements",
      "body",
      "try-on",
      "request",
    ]);
    expect(HOW_PHONES).toEqual(
      STEP_CLIPS.filter((c) => c.stage !== "pending"),
    );
  });

  it("a step shows its own screen, or the one before while its clip is pending", () => {
    let read = 0;
    STEP_CLIPS.forEach((clip, step) => {
      read += 1;
      const shown = HOW_PHONES[screenOf(step)];
      if (clip.stage !== "pending") expect(shown).toBe(clip);
      else
        expect(STEP_CLIPS.indexOf(shown)).toBeLessThan(step);
    });
    expect(read).toBe(5);
  });

  it("renders five step blocks, one sticky device with every screen and one device per screen under 744", () => {
    const { container } = render(<HowItWorks />);
    const how = container.querySelector("#how-it-works") as HTMLElement;
    const steps = how.querySelectorAll("ol[data-track='how-it-works'] > li");
    expect(steps).toHaveLength(5);
    const sticky = how.querySelectorAll("[data-step-screens]");
    expect(sticky).toHaveLength(1);
    expect(sticky[0].querySelectorAll("[data-layer]")).toHaveLength(
      HOW_PHONES.length,
    );
    expect(sticky[0].querySelectorAll("[data-layer='shown']")).toHaveLength(1);
    expect(how.querySelectorAll("[data-step-device] [data-device]")).toHaveLength(
      HOW_PHONES.length,
    );
    expect(how.querySelectorAll("[data-device]")).toHaveLength(
      HOW_PHONES.length + 1,
    );
    for (const el of steps) {
      expect(el.querySelector("h3")?.textContent).toBeTruthy();
      expect(el.querySelectorAll("[data-step-marker]")).toHaveLength(1);
    }
  });

  it("never dims a step's text: no opacity utility on any step text", () => {
    const { container } = render(<HowItWorks />);
    const text = container.querySelectorAll("[data-step] p, [data-step] h3");
    expect(text.length).toBe(15);
    for (const el of text) {
      let node: Element | null = el;
      while (node && !node.matches("[data-step]")) {
        expect(node.className).not.toMatch(/(^|\s)opacity-/);
        node = node.parentElement;
      }
    }
  });
});
