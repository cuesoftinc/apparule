import { afterEach, describe, expect, it, vi } from "vitest";
import { act, fireEvent, render, screen, within } from "@testing-library/react";
import { NAV_LINKS } from "./landing-content";
import { LandingNav } from "./LandingNav";
import { OPEN_SOURCE_NAV_LINKS } from "./open-source-content";

// P1 Nav (spec C85): under 834 the nav links live in the Menu sheet, a
// modal dialog named "Menu" whose focus starts on the first link and stays
// inside; Escape (wherever focus is), Close or a link closes it and returns
// focus to Menu; the page behind is inert and does not scroll while it is
// open. The open-source edition keeps Menu up to 1279 (C84, C87).

function setup() {
  render(
    <div className="landing">
      <LandingNav />
      <main>
        <a href="#behind">Behind the sheet</a>
      </main>
    </div>,
  );
  const menu = screen.getByRole("button", { name: "Menu" });
  return { menu };
}

function openMenu(menu: HTMLElement) {
  fireEvent.click(menu);
  return screen.getByRole("dialog", { name: "Menu" });
}

/** Closing fades out over 150 ms before the sheet leaves the page. */
function finishFade() {
  act(() => {
    vi.advanceTimersByTime(200);
  });
}

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllEnvs();
  document.documentElement.style.overflow = "";
});

describe("LandingNav Menu sheet", () => {
  it("is closed at first: Menu says so and no dialog exists", () => {
    const { menu } = setup();
    expect(menu).toHaveAttribute("aria-expanded", "false");
    expect(menu).toHaveAttribute("aria-haspopup", "dialog");
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("opens as a modal named Menu with every nav link, Close and one Get the App; focus starts on the first link and the page holds still", () => {
    const { menu } = setup();
    const sheet = openMenu(menu);
    expect(sheet).toHaveAttribute("aria-modal", "true");
    expect(menu).toHaveAttribute("aria-expanded", "true");
    const links = within(sheet)
      .getAllByRole("link")
      .filter((a) => a.hasAttribute("data-menu-link"));
    expect(links.map((a) => a.textContent)).toEqual(
      NAV_LINKS.map((l) => l.label),
    );
    expect(links.map((a) => a.getAttribute("href"))).toEqual(
      NAV_LINKS.map((l) => l.href),
    );
    expect(within(sheet).getByRole("button", { name: "Close" })).toBeTruthy();
    expect(
      within(sheet).getAllByRole("link", { name: "Get the App" }),
    ).toHaveLength(1);
    expect(document.activeElement).toBe(links[0]);
    expect(document.documentElement.style.overflow).toBe("hidden");
  });

  it("the open-source edition lists its four extra links in the sheet", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const { menu } = setup();
    const sheet = openMenu(menu);
    const labels = within(sheet)
      .getAllByRole("link")
      .filter((a) => a.hasAttribute("data-menu-link"))
      .map((a) => a.textContent);
    expect(labels).toEqual([
      ...NAV_LINKS.map((l) => l.label),
      ...OPEN_SOURCE_NAV_LINKS.map((l) => l.label),
    ]);
  });

  it("traps Tab inside the sheet in both directions", () => {
    const { menu } = setup();
    const sheet = openMenu(menu);
    const items = [...sheet.querySelectorAll<HTMLElement>("a[href], button")];
    const first = items[0];
    const last = items[items.length - 1];
    last.focus();
    fireEvent.keyDown(sheet, { key: "Tab" });
    expect(document.activeElement).toBe(first);
    first.focus();
    fireEvent.keyDown(sheet, { key: "Tab", shiftKey: true });
    expect(document.activeElement).toBe(last);
  });

  it("hears Escape and Tab wherever focus is, after a click on an empty part of the sheet drops it to the body", () => {
    vi.useFakeTimers();
    const { menu } = setup();
    const sheet = openMenu(menu);
    const items = [...sheet.querySelectorAll<HTMLElement>("a[href], button")];
    (document.activeElement as HTMLElement).blur();
    expect(document.activeElement).toBe(document.body);
    fireEvent.keyDown(document.body, { key: "Tab" });
    expect(document.activeElement).toBe(items[0]);
    (document.activeElement as HTMLElement).blur();
    fireEvent.keyDown(document.body, { key: "Tab", shiftKey: true });
    expect(document.activeElement).toBe(items[items.length - 1]);
    (document.activeElement as HTMLElement).blur();
    fireEvent.keyDown(document.body, { key: "Escape" });
    expect(menu).toHaveAttribute("aria-expanded", "false");
    expect(document.activeElement).toBe(menu);
    finishFade();
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("makes the page behind the sheet inert while it is open, and frees it on close", () => {
    vi.useFakeTimers();
    const { menu } = setup();
    const nav = screen.getByRole("navigation", { name: "Home" });
    const behind = screen.getByRole("link", { name: "Behind the sheet" });
    const sheet = openMenu(menu);
    expect(nav).toHaveAttribute("inert");
    expect(behind.closest("main")).toHaveAttribute("inert");
    expect(sheet.closest("[inert]")).toBeNull();
    fireEvent.keyDown(document, { key: "Escape" });
    expect(nav).not.toHaveAttribute("inert");
    expect(behind.closest("main")).not.toHaveAttribute("inert");
    expect(document.activeElement).toBe(menu);
  });

  it("has only the wordmark and Close in its top row", () => {
    const { menu } = setup();
    const sheet = openMenu(menu);
    const top = sheet.firstElementChild as HTMLElement;
    const names = [...top.querySelectorAll("a, button")].map((el) =>
      el.getAttribute("aria-label"),
    );
    expect(names).toEqual(["Apparule, back to the top", "Close"]);
  });

  it.each([
    [
      "Escape",
      (sheet: HTMLElement) => fireEvent.keyDown(sheet, { key: "Escape" }),
    ],
    [
      "Close",
      (sheet: HTMLElement) =>
        fireEvent.click(within(sheet).getByRole("button", { name: "Close" })),
    ],
    [
      "a link",
      (sheet: HTMLElement) =>
        fireEvent.click(within(sheet).getByRole("link", { name: "Trust" })),
    ],
  ])(
    "%s closes the sheet, frees the page and returns focus to Menu",
    (_name, act_) => {
      vi.useFakeTimers();
      const { menu } = setup();
      const sheet = openMenu(menu);
      act_(sheet);
      expect(document.documentElement.style.overflow).toBe("");
      expect(document.activeElement).toBe(menu);
      expect(menu).toHaveAttribute("aria-expanded", "false");
      expect(sheet).toHaveAttribute("data-state", "closing");
      finishFade();
      expect(screen.queryByRole("dialog")).toBeNull();
    },
  );

  it("the sheet fades on opacity only: 200 ms in, 150 ms out, none under Reduce Motion", () => {
    const { menu } = setup();
    const sheet = openMenu(menu);
    const classes = sheet.className.split(/\s+/);
    expect(classes).toEqual(
      expect.arrayContaining([
        "transition-opacity",
        "duration-200",
        "starting:opacity-0",
        "data-[state=closing]:duration-150",
        "motion-reduce:transition-none",
      ]),
    );
    expect(sheet.className).not.toMatch(/backdrop|blur|translate|scale/);
  });

  it("Menu shows only under 834, the links row only from 834", () => {
    const { menu } = setup();
    expect(menu.className).toContain("min-[834px]:hidden");
    const nav = screen.getByRole("navigation", { name: "Home" });
    expect(nav.querySelector("ul")?.className).toContain("min-[834px]:flex");
    expect(openMenu(menu).className).toContain("min-[834px]:hidden");
  });

  it("the open-source edition keeps Menu and the sheet up to 1279, where its extra links join the bar", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const { menu } = setup();
    expect(menu.className).toContain("min-[1280px]:hidden");
    expect(menu.className).not.toContain("min-[834px]:hidden");
    const sheet = openMenu(menu);
    expect(sheet.className).toContain("min-[1280px]:hidden");
    expect(sheet.className).not.toContain("min-[834px]:hidden");
  });
});
