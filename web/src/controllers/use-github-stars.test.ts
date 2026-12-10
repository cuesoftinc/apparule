// GitHub stars controller — runtime count with graceful "Star" fallback
// (pages.md A1/A7b; accuracy standard: no invented counts).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderHook, waitFor } from "@testing-library/react";

const stars = vi.fn<() => Promise<number | null>>();
vi.mock("@/models/repositories/github-repo", () => ({
  githubRepo: { stars: () => stars() },
}));

import { resetGithubStarsCache, useGithubStars } from "./use-github-stars";

beforeEach(() => {
  stars.mockReset();
  resetGithubStarsCache();
});

describe("useGithubStars", () => {
  it("shows the fetched count at its final value, never counting up (C85 §1.5)", async () => {
    stars.mockResolvedValue(1234);
    const seen: (number | null)[] = [];
    const { result } = renderHook(() => {
      const value = useGithubStars();
      seen.push(value);
      return value;
    });
    expect(result.current).toBeNull(); // neutral until the fetch lands
    await waitFor(() => expect(result.current).toBe(1234));
    // nothing between the neutral label and the real count
    expect(seen.filter((v) => v !== null && v !== 1234)).toEqual([]);
    expect(seen.filter((v) => v !== null).length).toBeGreaterThan(0);
  });

  it("stays null on failure — the badge keeps its neutral Star label", async () => {
    stars.mockResolvedValue(null);
    const { result } = renderHook(() => useGithubStars());
    await waitFor(() => expect(stars).toHaveBeenCalled());
    expect(result.current).toBeNull();
  });

  it("fetches once and shares the cache across subscribers", async () => {
    stars.mockResolvedValue(77);
    const { result: a } = renderHook(() => useGithubStars());
    const { result: b } = renderHook(() => useGithubStars());
    await waitFor(() => expect(a.current).toBe(77));
    await waitFor(() => expect(b.current).toBe(77));
    expect(stars).toHaveBeenCalledTimes(1);
  });
});
