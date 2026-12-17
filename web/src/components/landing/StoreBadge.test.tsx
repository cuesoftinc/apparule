import { afterEach, describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { StoreBadge, STORE_URLS } from "./StoreBadge";

// G7, store badges (spec C85 §1.9, decision 3): until a listing URL is set
// a badge is a picture that says Coming Soon (focusable, not-allowed pointer, no hover or press);
// with a URL it is a link whose states are strokes outside the box (D7);
// and a missing URL never holds back search or sharing (owner, 17 Dec 2026): the site is indexable whatever the
// store links say, a store without a URL is never a dead link, and Google Play stays a live link.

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
  it("without a URL a badge is a labelled picture that says it is coming soon: focusable, no hover or press", () => {
    let read = 0;
    for (const store of STORES) {
      STORE_URLS[store] = null;
      const { unmount } = render(<StoreBadge store={store} />);
      const el = badge(/App Store|Google Play/);
      expect(el).toHaveAttribute("role", "img");
      expect(el).toHaveAttribute("aria-disabled", "true");
      expect(el).toHaveAttribute(
        "aria-label",
        expect.stringMatching(/coming soon/),
      );
      expect(el.tabIndex).toBe(0);
      expect(el.className).toContain("cursor-not-allowed");
      expect(el.className).not.toMatch(/(^|\s)(hover|active):|transition/);
      expect(screen.getByText("Coming soon")).toBeInTheDocument();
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

  it("a store without a URL is never a dead link; Google Play is a live link to its listing", () => {
    STORE_URLS.appStore = null;
    const { container } = render(
      <>
        <StoreBadge store="appStore" />
        <StoreBadge store="googlePlay" />
      </>,
    );
    const links = [...container.querySelectorAll("a")];
    expect(links).toHaveLength(1);
    expect(links[0]).toHaveAttribute(
      "href",
      expect.stringMatching(
        /^https:\/\/play\.google\.com\/store\/apps\/details\?id=/,
      ),
    );
    for (const a of links) expect(a.getAttribute("href")).not.toMatch(/^(#|)$/);
    const soon = screen.getByLabelText(/App Store, coming soon/);
    expect(soon.tagName).not.toBe("A");
    expect(soon).toHaveAttribute("aria-disabled", "true");
    expect(soon).not.toHaveAttribute("href");
  });
});
