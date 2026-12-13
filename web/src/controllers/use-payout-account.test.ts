// Payout Account controller: the Paystack resolution states, the 3-fail
// support rule and the attach step (B8, C13).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { ApiError } from "@/lib/api";

const resolveBank = vi.fn();
const attachPayoutAccount = vi.fn();
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: {
    resolveBank: (...a: unknown[]) => resolveBank(...a),
    attachPayoutAccount: (...a: unknown[]) => attachPayoutAccount(...a),
  },
}));

import { MAX_RESOLUTION_FAILS, usePayoutAccount } from "./use-payout-account";

const resolved = {
  account_name: "KIKI ADEYEMI",
  bank_code: "058",
  account_number: "0123456789",
};

beforeEach(() => {
  resolveBank.mockReset();
  attachPayoutAccount.mockReset();
});

describe("usePayoutAccount", () => {
  it("moves idle to resolving to resolved", async () => {
    let finish: (v: unknown) => void = () => {};
    resolveBank.mockReturnValue(new Promise((r) => (finish = r)));
    const { result } = renderHook(() => usePayoutAccount());
    expect(result.current.resolution.phase).toBe("idle");
    let pending: Promise<void> = Promise.resolve();
    act(() => {
      pending = result.current.resolve("058", "0123456789");
    });
    expect(result.current.resolution.phase).toBe("resolving");
    await act(async () => {
      finish(resolved);
      await pending;
    });
    expect(result.current.resolution).toEqual({
      phase: "resolved",
      resolution: resolved,
    });
  });

  it("shows the mismatch message and counts the failure", async () => {
    resolveBank.mockRejectedValue(
      new ApiError("bank_name_mismatch", "Names differ", 422),
    );
    const { result } = renderHook(() => usePayoutAccount());
    await act(() => result.current.resolve("058", "1111111111"));
    expect(result.current.resolution).toEqual({
      phase: "failed",
      message: "Names differ",
    });
    expect(result.current.failCount).toBe(1);
    expect(result.current.exhausted).toBe(false);
  });

  it("an account the API never pays is unavailable, never a counted failure", async () => {
    resolveBank.mockRejectedValue(
      new ApiError(
        "forbidden",
        "Payout details can't be added to this account.",
        403,
        { reason: "payouts_unavailable" },
      ),
    );
    const { result } = renderHook(() => usePayoutAccount());
    for (let i = 0; i < MAX_RESOLUTION_FAILS; i += 1) {
      await act(() => result.current.resolve("058", "0123456789"));
    }
    expect(result.current.resolution).toEqual({
      phase: "unavailable",
      message: "Payout details can't be added to this account.",
    });
    expect(result.current.failCount).toBe(0);
    expect(result.current.exhausted).toBe(false);
  });

  it("offers support after the third failure", async () => {
    resolveBank.mockRejectedValue(new Error("down"));
    const { result } = renderHook(() => usePayoutAccount());
    for (let i = 0; i < MAX_RESOLUTION_FAILS; i += 1) {
      await act(() => result.current.resolve("058", "0123456789"));
    }
    expect(result.current.exhausted).toBe(true);
    expect(result.current.failedCopy).toBe(
      "We couldn't verify this account after 3 tries.",
    );
  });

  it("a resolved account clears the failure count", async () => {
    resolveBank.mockRejectedValueOnce(new Error("down"));
    resolveBank.mockResolvedValueOnce(resolved);
    const { result } = renderHook(() => usePayoutAccount());
    await act(() => result.current.resolve("058", "0123456789"));
    await act(() => result.current.resolve("058", "0123456789"));
    expect(result.current.failCount).toBe(0);
  });

  it("attaches only a resolved account", async () => {
    attachPayoutAccount.mockResolvedValue({ kyc_state: "verified" });
    const { result } = renderHook(() => usePayoutAccount());
    expect(await result.current.attach()).toBeNull();
    expect(attachPayoutAccount).not.toHaveBeenCalled();

    resolveBank.mockResolvedValue(resolved);
    await act(() => result.current.resolve("058", "0123456789"));
    let attached: unknown = null;
    await act(async () => {
      attached = await result.current.attach();
    });
    expect(attachPayoutAccount).toHaveBeenCalledWith("058", "0123456789");
    expect(attached).toEqual({ kyc_state: "verified" });
  });

  it("keeps the resolved name when attaching fails", async () => {
    resolveBank.mockResolvedValue(resolved);
    attachPayoutAccount.mockRejectedValue(
      new ApiError("provider_error", "Bank is unavailable", 502),
    );
    const { result } = renderHook(() => usePayoutAccount());
    await act(() => result.current.resolve("058", "0123456789"));
    await act(() => result.current.attach());
    expect(result.current.attachError).toBe("Bank is unavailable");
    expect(result.current.resolution.phase).toBe("resolved");
  });
});
