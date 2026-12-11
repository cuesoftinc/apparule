// The addresses and bodies of the press and buyer account routes (R122).
import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
const apiFetchBlob = vi.fn();
vi.mock("@/lib/api", () => ({
  apiFetch: (...a: unknown[]) => apiFetch(...a),
  apiFetchBlob: (...a: unknown[]) => apiFetchBlob(...a),
}));
vi.mock("./account-repo", () => ({ accountRepo: {} }));
vi.mock("./posts-repo", () => ({ postsRepo: {} }));

import { pressRepo, verificationsRepo, wholesaleRepo } from "./trade-repo";

beforeEach(() => {
  vi.clearAllMocks();
  apiFetch.mockResolvedValue({});
});

describe("verificationsRepo", () => {
  it("lists a kind and state, with the cursor when there is one", async () => {
    await verificationsRepo.list("buyer", "pending");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/staff/verifications?kind=buyer&state=pending",
    );
    await verificationsRepo.list("press", "verified", "c2");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/staff/verifications?kind=press&state=verified&cursor=c2",
    );
  });

  it("decides one applicant with the note", async () => {
    await verificationsRepo.decide("press", "ada.o", "reject", "No proof");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/staff/verifications/press/ada.o",
      {
        method: "POST",
        json: { decision: "reject", note: "No proof" },
      },
    );
  });
});

describe("pressRepo", () => {
  it("sends the kind of a kit picture, photo unless told", async () => {
    await pressRepo.addKitImage("k1", "m1", "Page", "lookbook");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/press-kits/k1/images", {
      method: "POST",
      json: { media_id: "m1", caption: "Page", kind: "lookbook" },
    });
    await pressRepo.addKitImage("k1", "m2", "");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/press-kits/k1/images", {
      method: "POST",
      json: { media_id: "m2", caption: "", kind: "photo" },
    });
  });

  it("reads downloads, one file, the public profile and the live access", async () => {
    await pressRepo.kitDownloads("k1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/press-kits/k1/downloads");
    await pressRepo.kitFile("k1", "i 1");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/press-kits/k1/downloads/i%201",
    );
    await pressRepo.publicProfile("ada.o");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/press/ada.o");
    await pressRepo.liveAccess("live-1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/live/live-1/press-access");
  });
});

describe("wholesaleRepo", () => {
  it("places an order with lines and no prices", async () => {
    const lines = [{ post_id: "p1", size_label: "M", quantity: 6 }];
    await wholesaleRepo.placeOrder("amara", { note: "Spring", lines });
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/designers/amara/wholesale-orders",
      {
        method: "POST",
        json: { note: "Spring", lines },
      },
    );
  });

  it("lists with the side, state and cursor it was given", async () => {
    await wholesaleRepo.orders();
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/me/wholesale-orders");
    await wholesaleRepo.orders("designer", "requested", "c3");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/me/wholesale-orders?as=designer&state=requested&cursor=c3",
    );
    await wholesaleRepo.samples("buyer");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/me/sample-requests?as=buyer",
    );
  });

  it("answers an order and a sample", async () => {
    await wholesaleRepo.declineOrder("o1", "Out of stock");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/wholesale-orders/o1/decline",
      {
        method: "POST",
        json: { note: "Out of stock" },
      },
    );
    await wholesaleRepo.decideSample("s1", "ship", "Tracking 1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/sample-requests/s1/ship", {
      method: "POST",
      json: { note: "Tracking 1" },
    });
  });

  it("reads the line sheet with the sign-in", async () => {
    await wholesaleRepo.lineSheet("amara");
    expect(apiFetchBlob).toHaveBeenCalledWith(
      "/v1/designers/amara/wholesale/line-sheet.csv",
    );
  });
});
