import { afterEach, describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { COMMERCIAL_LIVE } from "@/lib/site";
import { StoreBadge, StoreBadges, STORE_URLS } from "./StoreBadge";

// G7, store badges (spec C85 §1.9, decision 3): until a listing URL is set
// a badge is a plain picture (not focusable, no pointer, hover or press);
// with a URL it is a link whose states are strokes outside the box (D7);
// and apparule.com never goes live while either URL is missing.

const STORES = ["appStore", "googlePlay"] as const;
const saved = { ...STORE_URLS };

afterEach(() => {
  Object.assign(STORE_URLS, saved);
});

/** The badge's own box: the element carrying its accessible name. */
function badge(name: RegExp): HTMLElement {
  return screen.getByLabelText(name);
}

function inertFindings(el: HTMLElement): string[] {
  const out: string[] = [];
  const classes = el.className.toString();
  if (el.tabIndex >= 0 || el.matches("a, button, [tabindex]"))
    out.push("focusable");
  if (/\bcursor-pointer\b/.test(classes)) out.push("pointer");
  if (/(^|\s)(hover|active|focus|focus-visible):/.test(classes))
    out.push("a hover, press or focus style");
  if (/transition/.test(classes)) out.push("a transition");
  return out;
}

describe("G7 store badges", () => {
  it("without a URL a badge is a plain picture: not focusable, no pointer, hover or press", () => {
    let read = 0;
    for (const store of STORES) {
      STORE_URLS[store] = null;
      const { unmount } = render(<StoreBadge store={store} />);
      const el = badge(/App Store|Google Play/);
      expect(el).toHaveAttribute("role", "img");
      expect(inertFindings(el)).toEqual([]);
      expect(el.querySelector("a, button, [tabindex]")).toBeNull();
      read += 1;
      unmount();
    }
    console.info(`G7 read ${read} badges without a URL`);
    expect(read).toBe(2);
  });

  it("with a URL a badge is a link with the pointer, outside strokes for hover and press, and the focus ring", () => {
    STORE_URLS.appStore = "https://apps.apple.com/app/id0";
    render(<StoreBadge store="appStore" />);
    const link = screen.getByRole("link", {
      name: "Download on the App Store",
    });
    expect(link).toHaveAttribute("href", "https://apps.apple.com/app/id0");
    expect(inertFindings(link)).toContain("pointer");
    expect(link.className).toContain("hover:outline-2");
    expect(link.className).toContain("active:outline-2");
    expect(link.className).toContain("focus-visible:outline-ln-accent");
    expect(link.className).not.toMatch(/scale|shadow|transform/);
  });

  it("the guard sees a badge that is inert in name only", () => {
    const el = document.createElement("span");
    el.className = "cursor-pointer hover:opacity-90";
    el.tabIndex = 0;
    expect(inertFindings(el)).toEqual([
      "focusable",
      "pointer",
      "a hover, press or focus style",
    ]);
  });

  it("apparule.com is not live while either store URL is missing", () => {
    const missing = STORES.filter((store) => !saved[store]);
    console.info(
      `G7 read ${STORES.length} store URLs, ${missing.length} missing; COMMERCIAL_LIVE ${COMMERCIAL_LIVE}`,
    );
    if (missing.length > 0) expect(COMMERCIAL_LIVE).toBe(false);
  });

  it("renders both badges in one row", () => {
    render(<StoreBadges />);
    const name = /App Store|Google Play/;
    expect(
      screen.queryAllByRole("img", { name }).length +
        screen.queryAllByRole("link", { name }).length,
    ).toBe(2);
  });
});
