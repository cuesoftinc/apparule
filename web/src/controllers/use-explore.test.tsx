// Submitting the search that is already shown keeps its Designers results.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const search = vi.fn();
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: { search: (...a: unknown[]) => search(...a) },
}));
vi.mock("./use-feed", () => ({
  useFeed: () => ({ posts: [], loading: false, error: null }),
}));
vi.mock("./use-fx-rates", () => ({ useFxRates: () => null }));

import { useExplore } from "./use-explore";

beforeEach(() => {
  vi.clearAllMocks();
  search.mockResolvedValue({
    items: [{ username: "kente.studio", display_name: "Kente Studio" }],
    next_cursor: null,
  });
});

describe("useExplore submit", () => {
  it("does not drop the Designers to a loading state on the same query again", async () => {
    const { result } = renderHook(() => useExplore());
    act(() => result.current.submit("kente"));
    await waitFor(() => expect(result.current.designers).toHaveLength(1));
    act(() => result.current.submit("kente"));
    expect(result.current.designers).toHaveLength(1);
    expect(result.current.designersLoading).toBe(false);
    expect(search).toHaveBeenCalledTimes(1);
  });
});
