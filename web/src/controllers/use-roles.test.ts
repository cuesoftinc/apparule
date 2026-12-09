import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { ApiError } from "@/lib/api";

const get = vi.fn();
const enable = vi.fn();
const disable = vi.fn();
vi.mock("@/models/repositories/roles-repo", () => ({
  rolesRepo: {
    get: (...a: unknown[]) => get(...a),
    enable: (...a: unknown[]) => enable(...a),
    disable: (...a: unknown[]) => disable(...a),
  },
}));

import {
  MINOR_ORGANISER_REASON,
  roleBlockedReason,
  useRoles,
} from "./use-roles";

beforeEach(() => {
  get.mockReset();
  enable.mockReset();
  disable.mockReset();
});

describe("roleBlockedReason", () => {
  it("blocks only the organiser role for a 13 to 17 account", () => {
    expect(roleBlockedReason("organiser", "13_17")).toBe(
      MINOR_ORGANISER_REASON,
    );
    expect(roleBlockedReason("model", "13_17")).toBeNull();
    expect(roleBlockedReason("organiser", "18_plus")).toBeNull();
    expect(roleBlockedReason("organiser", null)).toBeNull();
  });
});

describe("useRoles", () => {
  it("reads the roles and switches one on and off", async () => {
    get.mockResolvedValue({ roles: [], age_band: "18_plus" });
    enable.mockResolvedValue({ roles: ["model"] });
    disable.mockResolvedValue({ roles: [] });
    const { result } = renderHook(() => useRoles());
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(result.current.isModel).toBe(false);
    await act(async () => {
      await result.current.enable("model");
    });
    expect(enable).toHaveBeenCalledWith("model");
    expect(result.current.isModel).toBe(true);
    await act(async () => {
      await result.current.disable("model");
    });
    expect(result.current.isModel).toBe(false);
  });

  it("says why when the API refuses organiser for a minor", async () => {
    get.mockResolvedValue({ roles: [], age_band: "13_17" });
    enable.mockRejectedValue(new ApiError("age_band", "no", 403));
    const { result } = renderHook(() => useRoles());
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(result.current.blockedReason("organiser")).toBe(
      MINOR_ORGANISER_REASON,
    );
    await act(async () => {
      await result.current.enable("organiser");
    });
    expect(result.current.failure).toBe(MINOR_ORGANISER_REASON);
    expect(result.current.isOrganiser).toBe(false);
  });
});
