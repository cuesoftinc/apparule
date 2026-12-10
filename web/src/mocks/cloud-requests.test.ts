import { describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { getStore } from "./store";

const STAFF = "kiki.adeyemi";

function failure(run: () => unknown): MockApiError {
  try {
    run();
  } catch (e) {
    if (e instanceof MockApiError) return e;
    throw e;
  }
  throw new Error("expected a MockApiError");
}

describe("mock cloud requests", () => {
  it("a person files a request and sees it first in their own list", () => {
    const cloud = getStore().cloudRequests;
    const made = cloud.request(STAFF, "Four seats");
    expect(made.status).toBe("queued");
    expect(cloud.list(STAFF).items[0].id).toBe(made.id);
  });

  it("notes over 2000 characters are refused", () => {
    const e = failure(() =>
      getStore().cloudRequests.request(STAFF, "x".repeat(2001)),
    );
    expect(e.status).toBe(422);
  });

  it("the queue is staff only, open first, and filters by status", () => {
    const cloud = getStore().cloudRequests;
    expect(failure(() => cloud.queue("tunde.o", null)).status).toBe(403);
    const all = cloud.queue(STAFF, null).items;
    const firstClosed = all.findIndex(
      (r) => !["queued", "provisioning"].includes(r.status),
    );
    if (firstClosed >= 0) {
      expect(
        all
          .slice(firstClosed)
          .every((r) => !["queued", "provisioning"].includes(r.status)),
      ).toBe(true);
    }
    expect(
      cloud
        .queue(STAFF, "provisioning")
        .items.every((r) => r.status === "provisioning"),
    ).toBe(true);
    expect(failure(() => cloud.queue(STAFF, "bogus")).status).toBe(422);
  });

  it("walks a request to active, tells the requester and keeps the address", () => {
    const store = getStore();
    const cloud = store.cloudRequests;
    const target = cloud
      .queue(STAFF, "queued")
      .items.find((r) => r.requester.username === "tunde.o")!;
    const before = store.notifications.length;
    cloud.setStatus(STAFF, target.id, { status: "provisioning" });
    expect(
      failure(() => cloud.setStatus(STAFF, target.id, { status: "active" }))
        .status,
    ).toBe(422);
    const done = cloud.setStatus(STAFF, target.id, {
      status: "active",
      instance_url: "https://shop.example.com",
    });
    expect(done.instance_url).toBe("https://shop.example.com");
    expect(store.notifications.length).toBe(before + 2);
    expect(store.notifications[0]).toMatchObject({
      kind: "instance_request",
      payload_ref: target.id,
      text: "Your cloud instance is ready at https://shop.example.com",
    });
    expect(
      failure(() =>
        cloud.setStatus(STAFF, target.id, { status: "provisioning" }),
      ).status,
    ).toBe(409);
  });

  it("rejecting needs a reason and a missing request is 404", () => {
    const cloud = getStore().cloudRequests;
    const made = cloud.request(STAFF, "Another");
    expect(
      failure(() => cloud.setStatus(STAFF, made.id, { status: "rejected" }))
        .status,
    ).toBe(422);
    expect(
      failure(() =>
        cloud.setStatus(STAFF, "inst-missing", { status: "cancelled" }),
      ).status,
    ).toBe(404);
    expect(
      failure(() =>
        cloud.setStatus("tunde.o", made.id, { status: "cancelled" }),
      ).status,
    ).toBe(403);
  });
});
