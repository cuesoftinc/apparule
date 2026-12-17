import { renderHook, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const body = vi.fn();
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: { body: () => body() },
}));

import { useBodySkin } from "./use-body-skin";

const look = (over: Record<string, unknown>) => ({
  status: "no_measurements",
  sex: "women",
  look: {
    hair: "bob",
    hair_colour: "black",
    skin_tone: "medium",
    skin_tone_chosen: false,
    ...over,
  },
});

describe("useBodySkin", () => {
  beforeEach(() => body.mockReset());

  it("wears the tone read from the shopper's photo until they pick one", async () => {
    body.mockResolvedValue(
      look({ skin_tone: "very_deep", skin_tone_source: "photo" }),
    );
    const { result } = renderHook(() => useBodySkin());
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.skin).toBe("#51331d");
  });

  it("wears a tone the shopper picked, whatever the photo said", async () => {
    body.mockResolvedValue(
      look({
        skin_tone: "light",
        skin_tone_chosen: true,
        skin_tone_source: "chosen",
      }),
    );
    const { result } = renderHook(() => useBodySkin());
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.skin).toBe("#d2ab94");
  });
});
