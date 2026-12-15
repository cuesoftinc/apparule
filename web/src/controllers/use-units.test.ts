// The saved unit is the one source: a cm pick on the account shows as cm, and a pick made before it was saved goes up once.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const me = vi.fn();
const updateMe = vi.fn();

vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: {
    restore: () => me(),
    updateMe: (p: unknown) => updateMe(p),
  },
}));

beforeEach(() => {
  vi.resetModules();
  me.mockReset();
  updateMe.mockReset().mockResolvedValue({});
  window.localStorage.clear();
});

async function units() {
  const { useUnits } = await import("./use-units");
  return renderHook(() => useUnits());
}

describe("useUnits", () => {
  it("asks the account as a quiet probe and writes nothing when signed out", async () => {
    me.mockRejectedValue(new Error("signed out"));
    window.localStorage.setItem("apparule.unit_system", "metric");
    await units();
    await waitFor(() => expect(me).toHaveBeenCalledTimes(1));
    expect(updateMe).not.toHaveBeenCalled();
  });

  it("shows a saved cm preference as metric", async () => {
    me.mockResolvedValue({ measurement_unit: "cm" });
    const { result } = await units();
    await waitFor(() => expect(result.current.system).toBe("metric"));
  });

  it("shows a saved inch preference over a region default", async () => {
    window.localStorage.setItem("apparule.unit_system", "metric");
    me.mockResolvedValue({ measurement_unit: "in" });
    const { result } = await units();
    await waitFor(() => expect(result.current.system).toBe("imperial"));
  });

  it("sends a pick made before any was saved, and saves each new pick", async () => {
    window.localStorage.setItem("apparule.unit_system", "metric");
    me.mockResolvedValue({ measurement_unit: null });
    const { result } = await units();
    await waitFor(() =>
      expect(updateMe).toHaveBeenCalledWith({ measurement_unit: "cm" }),
    );
    act(() => result.current.setSystem("imperial"));
    await waitFor(() =>
      expect(updateMe).toHaveBeenLastCalledWith({ measurement_unit: "in" }),
    );
  });
});
