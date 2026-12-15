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

  it("sends a copy with the designer's confirmation and keeps the link token in the body", async () => {
    await clientsRepo.sendCopy("c1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/designer/clients/c1/copy", {
      method: "POST",
      json: { consent_confirmed: true },
    });
    await clientsRepo.revokeCopies("c1");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/designer/clients/c1/copy", {
      method: "DELETE",
    });
    await clientsRepo.copyLink("tok");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/client-copy/open", {
      method: "POST",
      json: { token: "tok" },
    });
    await clientsRepo.stopCopies("tok");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/client-copy/opt-out", {
      method: "POST",
      json: { token: "tok" },
    });
  });

  it("asks for consent by link, cancels it, and keeps the link token in the body", async () => {
    await clientsRepo.askConsent("c1", ["bust", "waist"]);
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/designer/clients/c1/consent",
      { method: "POST", json: { measures: ["bust", "waist"] } },
    );
    await clientsRepo.cancelConsent("c1");
    expect(apiFetch).toHaveBeenLastCalledWith(
      "/v1/designer/clients/c1/consent",
      { method: "DELETE" },
    );
    await clientsRepo.consentLink("tok");
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/client-consent/open", {
      method: "POST",
      json: { token: "tok" },
    });
    await clientsRepo.decideConsent("tok", {
      decision: "agree",
      text_version: "1",
      age_band: "13_17",
      answered_by: "parent",
    });
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/client-consent/decision", {
      method: "POST",
      json: {
        token: "tok",
        decision: "agree",
        text_version: "1",
        age_band: "13_17",
        answered_by: "parent",
      },
    });
    await clientsRepo.decideConsent("tok", { decision: "withdraw" });
    expect(apiFetch).toHaveBeenLastCalledWith("/v1/client-consent/decision", {
      method: "POST",
      json: { token: "tok", decision: "withdraw" },
    });
  });
});
