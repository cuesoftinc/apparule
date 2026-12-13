import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
const uploadWithTicket = vi.fn();
vi.mock("@/lib/api", async () => {
  const actual = await vi.importActual<typeof import("@/lib/api")>("@/lib/api");
  return { ...actual, apiFetch: (...a: unknown[]) => apiFetch(...a) };
});
vi.mock("@/config/env", () => ({ env: { testMode: false } }));
vi.mock("./upload", async () => {
  const actual = await vi.importActual<typeof import("./upload")>("./upload");
  return {
    ...actual,
    uploadWithTicket: (...a: unknown[]) => uploadWithTicket(...a),
    throughColdStart: (send: () => Promise<unknown>) => send(),
    pollUntil: async (read: () => Promise<unknown>) => read(),
  };
});

import { reviewsRepo } from "./reviews-repo";

const file = (name: string) => new File(["x"], name, { type: "image/jpeg" });

beforeEach(() => {
  apiFetch.mockReset();
  uploadWithTicket.mockReset().mockResolvedValue({});
});

describe("reviewsRepo.uploadPhotos", () => {
  it("asks for one ticket with the photo count and sends every file through it", async () => {
    apiFetch
      .mockResolvedValueOnce({
        id: "b1",
        status: "awaiting_upload",
        items: [],
        upload: { ticket: "t", url: "/u", fields: ["images"] },
      })
      .mockResolvedValueOnce({
        id: "b1",
        status: "ready",
        items: [{ id: "m1" }, { id: "m2" }, { id: "m3" }],
      });
    const ids = await reviewsRepo.uploadPhotos("req-1", [
      file("a.jpg"),
      file("b.jpg"),
      file("c.jpg"),
    ]);
    expect(ids).toEqual(["m1", "m2", "m3"]);
    expect(apiFetch).toHaveBeenNthCalledWith(
      1,
      "/v1/requests/req-1/review-photos/tickets",
      { method: "POST", json: { count: 3 } },
    );
    expect(uploadWithTicket).toHaveBeenCalledTimes(1);
    expect(uploadWithTicket.mock.calls[0]![1]).toHaveLength(3);
  });

  it("fails when the gate stored fewer photos than were sent", async () => {
    apiFetch
      .mockResolvedValueOnce({
        id: "b1",
        status: "awaiting_upload",
        items: [],
        upload: { ticket: "t", url: "/u", fields: ["images"] },
      })
      .mockResolvedValueOnce({
        id: "b1",
        status: "ready",
        items: [{ id: "m1" }],
      });
    await expect(
      reviewsRepo.uploadPhotos("req-1", [file("a.jpg"), file("b.jpg")]),
    ).rejects.toMatchObject({ code: "upload_failed" });
  });
});
