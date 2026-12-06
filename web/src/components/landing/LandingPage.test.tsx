import { existsSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { LandingPage } from "./LandingPage";
import { StoreBadge, STORE_URLS } from "./StoreBadge";
import {
  FOOTER,
  GET_FACES,
  HERO_POST,
  LOOKS,
  MARKET_POST,
  NAV_LINKS,
  PHONE_FALLBACK,
  REDUCED_STILLS,
  RUNWAY_STRIP,
  SCENES,
} from "./landing-content";
import { LANDING_PICTURES, LANDING_WIDTHS } from "./landing-pictures";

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
      "scenes-still",
      "designers",
      "fashion-weeks",
      "trust",
      "get-the-app",
    ]);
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
    expect(footer).toHaveTextContent(
      "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.",
    );
  });

  it("shows prices with the symbol, never a currency code (C60)", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(container.textContent).not.toMatch(/\b(NGN|GBP|USD|EUR)\b/);
    for (const look of Object.values(LOOKS))
      expect(container.textContent).toContain(look.price);
    expect(HERO_POST.price).toMatch(/^£/);
  });

  it("makes no sample control tappable: Follow, like and save are plain markup", () => {
    const { container } = render(<LandingPage today="2026-12-06" />);
    expect(container.querySelectorAll("button")).toHaveLength(0);
  });

  it("renders the storyboards and the Reduce Motion stills from the same content", () => {
    render(<LandingPage today="2026-12-06" />);
    expect(SCENES).toHaveLength(3);
    for (const scene of SCENES) expect(scene.keyframes).toHaveLength(4);
    expect(screen.getAllByText("Scroll 100%")).toHaveLength(3);
    expect(screen.getAllByText("Still Frame")).toHaveLength(
      REDUCED_STILLS.length,
    );
    expect(screen.getAllByText(PHONE_FALLBACK.caption)).toHaveLength(
      PHONE_FALLBACK.stills.length,
    );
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
      ...Object.values(LOOKS).map((l) => l.picture),
      ...RUNWAY_STRIP.map((p) => p.picture),
      ...SCENES.flatMap((s) => s.keyframes.map((k) => k.picture)),
      ...REDUCED_STILLS.map((s) => s.picture),
      ...PHONE_FALLBACK.stills.map((s) => s.picture),
      ...GET_FACES,
    ];
    for (const picture of named)
      expect(LANDING_PICTURES).toHaveProperty(picture);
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

describe("StoreBadge", () => {
  it("is a picture, not a control, until the store listing URL is set", () => {
    expect(STORE_URLS.appStore).toBeNull();
    render(<StoreBadge store="appStore" />);
    expect(
      screen.getByRole("img", { name: "Download on the App Store" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("link")).toBeNull();
  });
});
