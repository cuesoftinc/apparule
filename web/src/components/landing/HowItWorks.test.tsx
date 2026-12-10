import { render } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { HowItWorks, STEP_CLIPS } from "./HowItWorks";
import { HOW_PHONES } from "./landing-clips";
import { STEPS } from "./landing-content";

// How It Works (spec C85 P4): five steps, five clips in step order, each with
// a screen of its own (no step borrows another's), one sticky device holding
// the five, one device per step under 744, and no step text ever dimmed.

describe("How It Works", () => {
  it("has five steps and five clips in step order, each with its own screen", () => {
    expect(STEPS).toHaveLength(5);
    expect(STEP_CLIPS).toHaveLength(STEPS.length);
    expect(STEP_CLIPS).toBe(HOW_PHONES);
    expect(STEP_CLIPS.map((c) => c.id)).toEqual([
      "capture",
      "measurements",
      "body",
      "try-on",
      "request",
    ]);
    let read = 0;
    for (const clip of STEP_CLIPS) {
      read += 1;
      expect(clip.stage, clip.alt).not.toBe("pending");
      expect(clip.device).toBe("iphone");
    }
    expect(read).toBe(5);
    const screens = STEP_CLIPS.map((c) =>
      c.stage === "picture" ? c.picture : c.id,
    );
    expect(new Set(screens).size).toBe(5);
  });

  it("renders five step blocks, one sticky device with five screens and one device per step under 744", () => {
    const { container } = render(<HowItWorks />);
    const how = container.querySelector("#how-it-works") as HTMLElement;
    const steps = how.querySelectorAll("ol[data-track='how-it-works'] > li");
    expect(steps).toHaveLength(5);
    const sticky = how.querySelectorAll("[data-step-screens]");
    expect(sticky).toHaveLength(1);
    const layers = [...sticky[0].querySelectorAll<HTMLElement>("[data-layer]")];
    expect(layers.map((l) => l.dataset.layerClip)).toEqual(
      STEP_CLIPS.map((c) => c.id),
    );
    expect(sticky[0].querySelectorAll("[data-layer='shown']")).toHaveLength(1);
    expect(
      how.querySelectorAll("[data-step-device] [data-device]"),
    ).toHaveLength(5);
    expect(how.querySelectorAll("[data-device]")).toHaveLength(6);
    steps.forEach((el, index) => {
      expect(el.querySelector("h3")?.textContent).toBeTruthy();
      expect(el.querySelectorAll("[data-step-marker]")).toHaveLength(1);
      expect((el as HTMLElement).dataset.stepClip).toBe(STEP_CLIPS[index].id);
      expect(
        el.querySelectorAll("[data-step-device] [data-recording-screen]"),
      ).toHaveLength(1);
    });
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
