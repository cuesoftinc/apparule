import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", async () => {
  const actual = await vi.importActual<typeof import("@/lib/api")>("@/lib/api");
  return { ...actual, apiFetch: (...a: unknown[]) => apiFetch(...a) };
});

import { clientsRepo } from "./clients-repo";

beforeEach(() => {
  apiFetch.mockReset().mockResolvedValue({ items: [] });
});

describe("clientsRepo", () => {
  it("lists the book with the search and the sort it was asked for", async () => {
    await clientsRepo.list("  zain ", "measured");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/designer/clients?q=zain&sort=measured",
    );
    await clientsRepo.list("", "name");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/designer/clients");
  });

  it("keeps a client's typed measurements to that client and its idempotency key", async () => {
    await clientsRepo.addManualSession(
      "c1",
      [{ name: "waist", value_cm: 70 }],
      "key-1",
    );
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/designer/clients/c1/sessions",
      {
        method: "POST",
        json: {
          method: "manual",
          measurements: [{ name: "waist", value_cm: 70 }],
        },
        headers: { "Idempotency-Key": "key-1" },
      },
    );
  });

  it("asks and stops a share through the client's own route", async () => {
    await clientsRepo.requestShare("c1", "kiki");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/designer/clients/c1/share", {
      method: "POST",
      json: { username: "kiki" },
    });
    await clientsRepo.stopShare("c1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/designer/clients/c1/share", {
      method: "DELETE",
    });
  });

  it("gives the client accept, share and revoke", async () => {
    await clientsRepo.shareWith("amara.designs");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/me/measurement-shares", {
      method: "POST",
      json: { designer: "amara.designs" },
    });
    await clientsRepo.acceptShare("sh1");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/me/measurement-shares/sh1/accept",
      { method: "POST" },
    );
    await clientsRepo.revokeShare("sh1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/me/measurement-shares/sh1", {
      method: "DELETE",
    });
  });
});
