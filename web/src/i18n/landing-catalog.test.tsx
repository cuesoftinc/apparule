// The home page paints from the landing part of the English catalog alone (issue 458). This renders it with
// nothing else loaded and fails on any key that part lacks; the extractor script (npm run check:landing-catalog)
// fails the build when the part is stale or a landing component gains a dynamic lookup.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render } from "@testing-library/react";
import { I18nProvider } from "./I18nProvider";
import {
  ENGLISH,
  fullEnglishLoaded,
  loadFullEnglish,
  resetEnglishToLandingPart,
  setMissingKeyHandler,
} from "./messages";
import HomePage from "@/app/page";
import { ThemeProvider } from "@/design/ThemeProvider";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn() }),
  usePathname: () => "/",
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
});
