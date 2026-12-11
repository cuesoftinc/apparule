// An order thread's photos: a ticket from the order, the files to the
// gateway with it, the batch read until it is ready, the ids returned in order.
import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", async () => {
  const actual = await vi.importActual<typeof import("@/lib/api")>("@/lib/api");
  return { ...actual, apiFetch: (...a: unknown[]) => apiFetch(...a) };
});
vi.mock("@/config/env", () => ({ env: { testMode: false } }));

import { messagesRepo } from "./messages-repo";

const ticket = {
  ticket: "t-1",
  url: "/api/v1/uploads",
  fields: ["images"],
  max_files: 2,
  max_bytes: 10_000_000,
  expires_at: "2026-12-10T12:00:00Z",
};

beforeEach(() => {
  apiFetch.mockReset();
});

describe("messagesRepo.uploadPhotos for an order thread", () => {
  it("asks the order for a ticket, uploads with it and returns the ids", async () => {
    const photos = [
      new File(["a"], "a.jpg", { type: "image/jpeg" }),
      new File(["b"], "b.jpg", { type: "image/jpeg" }),
    ];
    apiFetch.mockImplementation(async (path: string) => {
      if (path === "/v1/requests/req-1/attachments/tickets") {
        return {
          id: "batch-1",
          status: "awaiting_upload",
          items: [],
          upload: ticket,
        };
      }
      if (path === "/api/v1/uploads") return {};
      if (path === "/v1/media/batches/batch-1") {
        return {
          id: "batch-1",
          status: "ready",
          items: [
            { id: "m-1", url: "u1" },
            { id: "m-2", url: "u2" },
          ],
        };
      }
      throw new Error(`unexpected ${path}`);
    });

    const ids = await messagesRepo.uploadPhotos(
      "req-1",
      photos,
      undefined,
      "requests",
    );

    expect(ids).toEqual(["m-1", "m-2"]);
    expect(apiFetch).toHaveBeenNthCalledWith(
      1,
      "/v1/requests/req-1/attachments/tickets",
      { method: "POST", json: { count: 2 } },
    );
    const upload = apiFetch.mock.calls[1]!;
    expect(upload[0]).toBe("/api/v1/uploads");
    expect(upload[1].headers).toEqual({ "Upload-Ticket": "t-1" });
  });

  it("a batch that comes back short is a failed upload", async () => {
    apiFetch.mockImplementation(async (path: string) =>
      path.endsWith("/tickets")
        ? {
            id: "batch-1",
            status: "awaiting_upload",
            items: [],
            upload: ticket,
          }
        : path === "/api/v1/uploads"
          ? {}
          : {
              id: "batch-1",
              status: "ready",
              items: [{ id: "m-1", url: "u1" }],
            },
    );
    await expect(
      messagesRepo.uploadPhotos(
        "req-1",
        [
          new File(["a"], "a.jpg", { type: "image/jpeg" }),
          new File(["b"], "b.jpg", { type: "image/jpeg" }),
        ],
        undefined,
        "requests",
      ),
    ).rejects.toMatchObject({ code: "upload_failed" });
  });
});
