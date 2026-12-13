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

describe("ordersRepo.sendMessage", () => {
  it("names uploaded photos by media_ids, in order, and sends no image_url", async () => {
    await ordersRepo.sendMessage("r1", {
      body: "",
      mediaIds: ["m-1", "m-2"],
    });
    expect(apiFetch).toHaveBeenCalledWith("/v1/requests/r1/messages", {
      method: "POST",
      json: { body: "", image_url: null, media_ids: ["m-1", "m-2"] },
    });
  });

  it("a text message carries no media_ids", async () => {
    await ordersRepo.sendMessage("r1", {
      body: "Ankle length",
      replyToId: "q1",
    });
    expect(apiFetch).toHaveBeenCalledWith("/v1/requests/r1/messages", {
      method: "POST",
      json: { body: "Ankle length", image_url: null, reply_to_id: "q1" },
    });
  });
});
