// A profile the server hides reads as blocked when the caller blocked it, and Unblock brings it back.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const blocked = vi.fn();
const unblock = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    blocked: (...a: unknown[]) => blocked(...a),
    unblock: (...a: unknown[]) => unblock(...a),
  },
}));

import { onBlockChange } from "./block-events";
import { useIsBlocked } from "./use-moderation";

beforeEach(() => {
  vi.clearAllMocks();
  blocked.mockResolvedValue({
    items: [{ account: { username: "kemi.asoebi" } }],
    next_cursor: null,
  });
  unblock.mockResolvedValue(undefined);
});

describe("useIsBlocked", () => {
  it("is true for an account the caller blocked, false for another", async () => {
    const { result: mine } = renderHook(() =>
      useIsBlocked("kemi.asoebi", true),
    );
    await waitFor(() => expect(mine.current.blocked).toBe(true));
    const { result: other } = renderHook(() => useIsBlocked("ada", true));
    await waitFor(() => expect(blocked).toHaveBeenCalledTimes(2));
    expect(other.current.blocked).toBe(false);
  });

  it("reads nothing while disabled", () => {
    renderHook(() => useIsBlocked("kemi.asoebi", false));
    expect(blocked).not.toHaveBeenCalled();
  });

  it("unblock calls the API, clears the flag and announces it", async () => {
    const seen = vi.fn();
    const off = onBlockChange(seen);
    const { result } = renderHook(() => useIsBlocked("kemi.asoebi", true));
    await waitFor(() => expect(result.current.blocked).toBe(true));
    await act(() => result.current.unblock());
    expect(unblock).toHaveBeenCalledWith("kemi.asoebi");
    expect(result.current.blocked).toBe(false);
    expect(seen).toHaveBeenCalledWith({
      username: "kemi.asoebi",
      blocked: false,
    });
    off();
  });
});
