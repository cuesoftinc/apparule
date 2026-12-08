// Owner: "Buttons never wobble". A card holding a control fades in plainly and never tilts or shakes; picture and phone cards keep their motion.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { render } from "@testing-library/react";

vi.mock("@/components/home/FashionCalendar", () => ({
  FashionCalendar: () => (
    <section id="fashion-weeks" aria-label="Fashion weeks" />
  ),
}));
vi.mock("@/models/repositories/github-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/github-repo")>();
  return { ...original, githubRepo: { stars: () => Promise.resolve(null) } };
});

import { LandingPage } from "../LandingPage";
import { OpenSourceSections } from "../open-source/OpenSourceSections";
import { StoreBadge, STORE_URLS } from "../StoreBadge";
import { CONTROL_SELECTOR, holdsControl } from "./controls";
import { Reveal } from "./Reveal";

const CSS = readFileSync(join(__dirname, "motion.css"), "utf8");

const editions = {
  "the app landing": () => <LandingPage today="2026-12-06" />,
  "the open-source landing": () => (
    <LandingPage today="2026-12-06">
      <OpenSourceSections />
    </LandingPage>
  ),
};

describe("Reveal around a control", () => {
  it("fades in plainly and never tilts, shakes or slides out", () => {
    const { container } = render(
      <Reveal tilt radius={20} from="left" stagger>
        <a href="#x">go</a>
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.plain).toBe("true");
    expect(el.dataset.from).toBe("fade");
    expect(el.dataset.tilt).toBeUndefined();
    expect(el.dataset.leave).toBeUndefined();
    expect(el.dataset.alt).toBeUndefined();
    expect(el.dataset.stagger).toBeUndefined();
    expect(el.style.getPropertyValue("--ln-r")).toBe("");
  });

  it("sees a control however deep, including a control drawn as a pill", () => {
    for (const inner of [
      <div key="a">
        <p>
          <button type="button">b</button>
        </p>
      </div>,
      <span key="b" data-control="">
        Follow
      </span>,
      <span key="c" role="tab" />,
    ]) {
      const { container, unmount } = render(<Reveal tilt>{inner}</Reveal>);
      expect((container.firstElementChild as HTMLElement).dataset.tilt).toBe(
        undefined,
      );
      unmount();
    }
  });

  it("keeps the tilt, shake and slide of a picture card", () => {
    const { container } = render(
      <Reveal tilt>
        <figure>a picture</figure>
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.plain).toBeUndefined();
    expect(el.dataset.tilt).toBe("true");
    expect(el.dataset.leave).toBe("true");
  });

  it("leaves a section's ground alone", () => {
    const { container } = render(
      <Reveal from="ground">
        <a href="#x">go</a>
      </Reveal>,
    );
    const el = container.firstElementChild as HTMLElement;
    expect(el.dataset.from).toBe("ground");
    expect(el.dataset.plain).toBeUndefined();
  });

  it("holdsControl reads nothing from an empty or missing element", () => {
    expect(holdsControl(null)).toBe(false);
    expect(holdsControl(document.createElement("div"))).toBe(false);
  });
});

describe.each(Object.entries(editions))("%s", (_name, page) => {
  it("no tilting, shaking or sliding card holds a control, and every card around a control is a plain fade", () => {
    const { container } = render(page());
    const controls = container.querySelectorAll(CONTROL_SELECTOR);
    expect(controls.length).toBeGreaterThan(10);

    for (const el of container.querySelectorAll("[data-tilt], [data-leave]"))
      expect(holdsControl(el), el.outerHTML.slice(0, 120)).toBe(false);

    for (const control of controls)
      for (
        let up = control.closest("[data-from]");
        up;
        up = up.parentElement?.closest("[data-from]") ?? null
      ) {
        const label = `${control.outerHTML.slice(0, 80)} in ${up.getAttribute("data-from")}`;
        if (up.getAttribute("data-from") === "ground") continue;
        expect(up.getAttribute("data-from"), label).toBe("fade");
        expect(up.hasAttribute("data-plain"), label).toBe(true);
        expect(up.hasAttribute("data-stagger"), label).toBe(false);
      }

    for (const control of controls) {
      expect(control.hasAttribute("data-from"), control.outerHTML).toBe(false);
      expect(control.closest("[data-pop]"), control.outerHTML).toBeNull();
      expect(control.querySelector("[data-pop]"), control.outerHTML).toBeNull();
    }
    expect(container.querySelectorAll("[data-magnetic]")).toHaveLength(0);
  });

  it("picture and phone cards keep their motion", () => {
    const { container } = render(page());
    expect(container.querySelectorAll("[data-tilt]").length).toBeGreaterThan(4);
    expect(
      container.querySelectorAll('[data-from="fan"][data-leave]').length,
    ).toBeGreaterThan(0);
  });
});

describe("a store badge", () => {
  it("is a plain link with a press and no lift, and a plain picture before its listing exists", () => {
    const original = { ...STORE_URLS };
    STORE_URLS.appStore = "https://example.com/app";
    const { container, unmount } = render(<StoreBadge store="appStore" />);
    const link = container.firstElementChild as HTMLElement;
    expect(link.tagName).toBe("A");
    expect(link.dataset.magnetic).toBeUndefined();
    expect(link.className).toContain("active:scale-[0.98]");
    expect(link.className).toContain("cursor-pointer");
    expect(link.className).not.toMatch(/translate/);
    unmount();
    Object.assign(STORE_URLS, original);
  });
});

describe("motion.css", () => {
  it("repeats the control list in the load-reveal :has rule", () => {
    const rule = CSS.slice(CSS.indexOf('[data-reveal="load"]:has('));
    const list = rule.slice(0, rule.indexOf("):not([data-from"));
    for (const selector of CONTROL_SELECTOR.split(", "))
      expect(list, selector).toContain(selector);
  });

  it("gives a plain reveal an opacity-only transition and the load rule an opacity-only animation", () => {
    const view = CSS.slice(CSS.indexOf('[data-plain][data-state="in"]'));
    const viewRule = view.slice(0, view.indexOf("}"));
    expect(viewRule).toContain("transition: opacity");
    expect(viewRule).not.toContain("ln-spring");
    const load = CSS.slice(CSS.indexOf('[data-reveal="load"]:has('));
    const loadRule = load.slice(load.indexOf("{"), load.indexOf("}"));
    expect(loadRule).toContain("animation: ln-opacity");
    expect(loadRule).not.toContain("ln-spring");
  });

  it("has no magnetic pull", () => {
    expect(CSS).not.toContain("magnetic");
  });
});
