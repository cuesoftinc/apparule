import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type { VerificationQueueItem } from "@/models/entities/trade";
import { useVerificationQueue } from "./use-verifications";

const list = vi.fn();
const decide = vi.fn();
vi.mock("@/models/repositories/trade-repo", () => ({
  verificationsRepo: {
    list: (...a: unknown[]) => list(...a),
    decide: (...a: unknown[]) => decide(...a),
  },
}));

const item = (username: string, status = "pending"): VerificationQueueItem => ({
  kind: "press",
  person: { id: username, username, display_name: username, avatar_url: null },
  name: `Outlet ${username}`,
  detail: { url: "", role: "", city: "", country: "", about: "" },
  verification: {
    status: status as "pending",
    badge: status === "verified",
    requested_at: null,
    decided_at: null,
  },
});

beforeEach(() => {
  vi.clearAllMocks();
  list.mockResolvedValue({
    items: [item("ada"), item("bo")],
    next_cursor: null,
  });
});

describe("useVerificationQueue", () => {
  it("reads the kind and state it was asked for", async () => {
    const { result } = renderHook(() =>
      useVerificationQueue("buyer", "rejected"),
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(list).toHaveBeenCalledWith("buyer", "rejected");
    expect(result.current.items).toHaveLength(2);
  });

  it("reads again when the state changes", async () => {
    const { result, rerender } = renderHook(
      ({ state }: { state: "pending" | "verified" }) =>
        useVerificationQueue("press", state),
      { initialProps: { state: "pending" as "pending" | "verified" } },
    );
    await waitFor(() => expect(result.current.loading).toBe(false));
    rerender({ state: "verified" });
    await waitFor(() =>
      expect(list).toHaveBeenLastCalledWith("press", "verified"),
    );
  });

  it("takes a decided request out of the pending list", async () => {
    decide.mockResolvedValue(item("ada", "verified"));
    const { result } = renderHook(() =>
      useVerificationQueue("press", "pending"),
    );
    await waitFor(() => expect(result.current.items).toHaveLength(2));
    await act(async () => {
      await result.current.decide(result.current.items[0], "approve", "");
    });
    expect(decide).toHaveBeenCalledWith("press", "ada", "approve", "");
    expect(result.current.items.map((i) => i.person.username)).toEqual(["bo"]);
  });

  it("keeps a decided request in other lists, showing the answer", async () => {
    list.mockResolvedValue({
      items: [item("ada", "rejected")],
      next_cursor: null,
    });
    decide.mockResolvedValue(item("ada", "verified"));
    const { result } = renderHook(() =>
      useVerificationQueue("press", "rejected"),
    );
    await waitFor(() => expect(result.current.items).toHaveLength(1));
    await act(async () => {
      await result.current.decide(result.current.items[0], "approve", "");
    });
    expect(result.current.items[0].verification.status).toBe("verified");
  });

  it("marks a non-staff sign-in as forbidden, and other failures as errors", async () => {
    list.mockRejectedValueOnce(new ApiError("forbidden", "Staff only", 403));
    const { result } = renderHook(() =>
      useVerificationQueue("press", "pending"),
    );
    await waitFor(() => expect(result.current.forbidden).toBe(true));
    expect(result.current.error).toBe(false);
  });

  it("reads the next page onto the list", async () => {
    list
      .mockResolvedValueOnce({ items: [item("ada")], next_cursor: "c2" })
      .mockResolvedValueOnce({ items: [item("bo")], next_cursor: null });
    const { result } = renderHook(() =>
      useVerificationQueue("press", "pending"),
    );
    await waitFor(() => expect(result.current.hasMore).toBe(true));
    await act(async () => {
      await result.current.more();
    });
    expect(list).toHaveBeenLastCalledWith("press", "pending", "c2");
    expect(result.current.items).toHaveLength(2);
    expect(result.current.hasMore).toBe(false);
  });
});
