// The home page paints from the landing part of the English catalog alone (issue 458). This renders it with
// nothing else loaded and fails on any key that part lacks; the extractor script (npm run check:landing-catalog)
// fails the build when the part is stale or a landing component gains a dynamic lookup.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { Suspense, startTransition } from "react";
import { act, render, screen } from "@testing-library/react";
import { I18nProvider, useT } from "./I18nProvider";
import {
  ENGLISH,
  fullEnglishLoaded,
  loadFullEnglish,
  resetEnglishToLandingPart,
  setMissingKeyHandler,
} from "./messages";
import HomePage from "@/app/page";
import { ThemeProvider } from "@/design/ThemeProvider";

let pathname = "/";
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn() }),
  usePathname: () => pathname,
}));
vi.mock("@/models/repositories/github-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/github-repo")>();
  return { ...original, githubRepo: { stars: () => Promise.resolve(null) } };
});
vi.mock("@/models/repositories/discord-repo", async (importOriginal) => {
  const original =
    await importOriginal<typeof import("@/models/repositories/discord-repo")>();
  return {
    ...original,
    discordRepo: { memberCount: () => Promise.resolve(164) },
  };
});

const missing: string[] = [];

beforeEach(() => {
  pathname = "/";
  missing.length = 0;
  resetEnglishToLandingPart();
  setMissingKeyHandler((key) => missing.push(key));
});

afterEach(async () => {
  setMissingKeyHandler(null);
  vi.unstubAllEnvs();
  await loadFullEnglish();
});

describe("landing part of the English catalog", () => {
  it("is a small part of the whole", async () => {
    const whole = (await import("./messages/en.json")).default;
    expect(Object.keys(ENGLISH).length).toBeLessThan(
      Object.keys(whole).length / 4,
    );
    expect(fullEnglishLoaded()).toBe(false);
  });

  for (const edition of ["open-source", "hosted"]) {
    it(`renders the ${edition} home page without a missing key`, async () => {
      vi.stubEnv("NEXT_PUBLIC_EDITION", edition);
      render(
        <I18nProvider>
          <ThemeProvider>{await HomePage()}</ThemeProvider>
        </I18nProvider>,
      );
      expect(missing).toEqual([]);
      expect(fullEnglishLoaded()).toBe(false);
    });
  }

  it("a visitor who navigates at once never sees a key of a page outside it", async () => {
    // a key the home page does not carry, asked for the way a sign-in screen asks
    const OUTSIDE = "bodyChoiceHeading";
    expect(Object.hasOwn(ENGLISH, OUTSIDE)).toBe(false);
    const shown: string[] = [];
    function Screen() {
      const t = useT();
      // the home page has its own words; the next route asks for the key
      const text = pathname === "/" ? "Home" : t(OUTSIDE);
      shown.push(text);
      return <p>{text}</p>;
    }
    const tree = () => (
      <Suspense fallback={null}>
        <I18nProvider>
          <Screen />
        </I18nProvider>
      </Suspense>
    );
    const view = render(tree());
    // the next route renders straight away, before the full catalog has been asked for
    pathname = "/signin";
    // the router's navigation is a transition, which keeps the old page up while the new one waits
    await act(async () => {
      startTransition(() => view.rerender(tree()));
    });
    const whole = (await import("./messages/en.json")).default;
    expect(await screen.findByText(whole[OUTSIDE])).toBeInTheDocument();
    expect(shown).not.toContain(OUTSIDE);
    expect(missing).toEqual([]);
  });
});
