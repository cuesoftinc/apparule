import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { ModelSummary } from "@/models/entities/modelling";

const list = vi.fn();
vi.mock("@/models/repositories/models-repo", () => ({
  modelsRepo: { list: (...a: unknown[]) => list(...a) },
  modelTagsRepo: {},
}));

import { useModelTagPicker } from "./use-models";

const model = (username: string): ModelSummary => ({
  person: {
    id: `acc-${username}`,
    username,
    display_name: username,
    avatar_url: null,
  },
  headline: "",
  city: null,
  height_cm: null,
  bookable: true,
  cover_url: null,
});

beforeEach(() => {
  list.mockReset();
  list.mockResolvedValue({
    items: ["a", "b", "c", "d", "e", "f"].map(model),
    next_cursor: null,
  });
});

describe("useModelTagPicker", () => {
  it("picks up to five models and stops at the sixth", async () => {
    const { result } = renderHook(() => useModelTagPicker());
    await waitFor(() => expect(result.current.results).toHaveLength(6));
    for (const name of ["a", "b", "c", "d", "e", "f"]) {
      act(() => result.current.toggle(model(name)));
    }
    expect(result.current.picked.map((m) => m.person.username)).toEqual([
      "a",
      "b",
      "c",
      "d",
      "e",
    ]);
    expect(result.current.full).toBe(true);
  });

  it("toggles a pick off and removes by name", async () => {
    const { result } = renderHook(() => useModelTagPicker([model("a")]));
    expect(result.current.isPicked("a")).toBe(true);
    act(() => result.current.toggle(model("a")));
    expect(result.current.isPicked("a")).toBe(false);
    act(() => result.current.toggle(model("b")));
    act(() => result.current.remove("b"));
    expect(result.current.picked).toEqual([]);
  });

  it("searches as the query changes", async () => {
    const { result } = renderHook(() => useModelTagPicker());
    await waitFor(() => expect(list).toHaveBeenCalledWith({ q: "" }));
    act(() => result.current.setQuery("ada"));
    await waitFor(() => expect(list).toHaveBeenCalledWith({ q: "ada" }));
  });
});
