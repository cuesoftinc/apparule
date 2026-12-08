import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", async () => {
  const actual = await vi.importActual<typeof import("@/lib/api")>("@/lib/api");
  return { ...actual, apiFetch: (...a: unknown[]) => apiFetch(...a) };
});

import { ordersRepo } from "./orders-repo";

beforeEach(() => {
  apiFetch.mockReset().mockResolvedValue({ id: "r1" });
});

describe("ordersRepo.quote", () => {
  it("sends the amount and the date, and names no currency (C72)", async () => {
    await ordersRepo.quote("r1", 8_500_000, "2026-12-20");
    expect(apiFetch).toHaveBeenCalledWith("/v1/requests/r1/quote", {
      method: "POST",
      json: { quote_cents: 8_500_000, due_at: "2026-12-20" },
    });
  });
});
