// The legal line of every footer on a page built in one year and read in a later one.
import { act, type ReactElement } from "react";
import { hydrateRoot } from "react-dom/client";
import { renderToString } from "react-dom/server";
import { afterEach, describe, expect, it, vi } from "vitest";
import ApiReferencePage from "@/app/docs/api/page";
import { LandingFooter } from "@/components/landing/LandingFooter";
import { MarketingFooter } from "./MarketingFooter";

vi.mock("@/components/landing/LandingNav", () => ({ LandingNav: () => null }));
vi.mock("@/components/landing/PublicTheme", () => ({
  PublicTheme: () => null,
}));
vi.mock("@/components/landing/landing-fonts", () => ({
  landingBody: { variable: "" },
  landingDisplay: { variable: "" },
}));
vi.mock("@/components/home/PageViewTracker", () => ({
  PageViewTracker: () => null,
}));
vi.mock("@/components/docs/ScalarApiReferenceLazy", () => ({
  ScalarApiReferenceLazy: () => null,
}));

const line = (year: number) =>
  `© Cuesoft Inc. ${year}. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.`;

describe("the year of the legal line", () => {
  afterEach(() => vi.useRealTimers());

  it.each<[string, () => ReactElement]>([
    ["the landing footer", () => <LandingFooter />],
    ["the marketing footer", () => <MarketingFooter />],
    ["the API reference", () => <ApiReferencePage />],
  ])("is the reader's own on %s", async (_, page) => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-31T12:00:00Z"));
    const host = document.createElement("div");
    host.innerHTML = renderToString(page());
    expect(host).toHaveTextContent(line(2026));

    vi.setSystemTime(new Date("2031-06-01T12:00:00Z"));
    document.body.append(host);
    const errors: unknown[] = [];
    const root = await act(async () =>
      hydrateRoot(host, page(), {
        onRecoverableError: (error) => errors.push(error),
      }),
    );
    expect(host).toHaveTextContent(line(2031));
    expect(errors).toEqual([]);
    await act(async () => root.unmount());
    host.remove();
  });
});
