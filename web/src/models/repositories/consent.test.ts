// The consent the sign-in line covers (C116): which documents an account still
// needs, written once, and the retry a consent_required refusal gets.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import { baseAccount } from "@/components/dashboard/settings/settings-test-utils";
import {
  afterConsent,
  missingConsent,
  recordConsentOnce,
  resetConsentWrites,
} from "./consent";

const recorded = (body: string) =>
  new Response(
    JSON.stringify({
      ...JSON.parse(body),
      accepted_at: "2026-12-08T10:00:00Z",
    }),
    { status: 201, headers: { "Content-Type": "application/json" } },
  );

const pending = {
  state: "pending" as const,
  parent_email: "mum@example.com",
  sent_at: null,
  expires_at: null,
  expired: false,
};

beforeEach(() => resetConsentWrites());
afterEach(() => vi.unstubAllGlobals());

describe("missingConsent", () => {
  it.each([
    [
      "18 or over with none",
      { age_band: "18_plus" as const },
      ["tos", "privacy"],
    ],
    ["an older account with no band field", {}, ["tos", "privacy"]],
    ["before the age step", { age_band: null }, []],
    [
      "13 to 17 waiting for a parent",
      { age_band: "13_17" as const, parent_consent: pending },
      [],
    ],
    [
      "13 to 17 declined",
      {
        age_band: "13_17" as const,
        parent_consent: { ...pending, state: "declined" as const },
      },
      [],
    ],
    [
      "13 to 17 with no state",
      { age_band: "13_17" as const, parent_consent: null },
      [],
    ],
    [
      "13 to 17 approved",
      {
        age_band: "13_17" as const,
        parent_consent: { ...pending, state: "approved" as const },
      },
      ["tos", "privacy"],
    ],
    [
      "one document already recorded",
      {
        age_band: "18_plus" as const,
        consent: [
          {
            document: "tos" as const,
            version: "1.0",
            accepted_at: "2026-01-01T00:00:00Z",
          },
        ],
      },
      ["privacy"],
    ],
  ])("%s", (_name, overrides, want) => {
    expect(missingConsent(baseAccount(overrides))).toEqual(want);
  });
});

describe("recordConsentOnce", () => {
  it("writes each missing document once, however often it is asked", async () => {
    const fetch = vi.fn(async (_url: string, init: RequestInit) =>
      recorded(String(init.body)),
    );
    vi.stubGlobal("fetch", fetch);
    const account = baseAccount({ age_band: "18_plus" });
    const [a, b] = await Promise.all([
      recordConsentOnce(account),
      recordConsentOnce(account),
    ]);
    expect(a).toEqual(b);
    // A stale copy of the account without the records writes nothing more.
    expect(await recordConsentOnce(account)).toEqual([]);
    expect(fetch.mock.calls.map(([url, init]) => [url, init.body])).toEqual([
      ["/api/v1/consent", JSON.stringify({ document: "tos", version: "1" })],
      [
        "/api/v1/consent",
        JSON.stringify({ document: "privacy", version: "1" }),
      ],
    ]);
  });

  it("never rejects, and a later call writes what failed", async () => {
    const fetch = vi
      .fn()
      .mockRejectedValueOnce(new TypeError("offline"))
      .mockImplementation(async (_url: string, init: RequestInit) =>
        recorded(String(init.body)),
      );
    vi.stubGlobal("fetch", fetch);
    const account = baseAccount({ age_band: "18_plus" });
    expect(await recordConsentOnce(account)).toEqual([]);
    const later = await recordConsentOnce(account);
    expect(later.map((r) => r.document)).toEqual(["tos", "privacy"]);
  });
});

describe("afterConsent", () => {
  /** GET /me answers the account as the server holds it; POST /consent records. */
  function server(account: ReturnType<typeof baseAccount>) {
    const posted: unknown[] = [];
    const fetch = vi.fn(async (url: string, init?: RequestInit) => {
      if ((init?.method ?? "GET") === "GET" && String(url).endsWith("/v1/me")) {
        return new Response(JSON.stringify(account), {
          status: 200,
          headers: { "Content-Type": "application/json" },
        });
      }
      posted.push(JSON.parse(String(init?.body)));
      return recorded(String(init?.body));
    });
    vi.stubGlobal("fetch", fetch);
    return posted;
  }

  const refusedOnce = () =>
    vi
      .fn()
      .mockRejectedValueOnce(
        new ApiError("consent_required", "Accept the terms", 403),
      )
      .mockResolvedValue("stored");

  it("records both documents on consent_required and runs the call once more", async () => {
    const posted = server(baseAccount({ age_band: "18_plus", consent: [] }));
    const call = refusedOnce();
    await expect(afterConsent(call)).resolves.toBe("stored");
    expect(call).toHaveBeenCalledTimes(2);
    expect(posted).toEqual([
      { document: "tos", version: "1" },
      { document: "privacy", version: "1" },
    ]);
  });

  it("records only the document the account is missing", async () => {
    const posted = server(
      baseAccount({
        age_band: "18_plus",
        consent: [
          {
            document: "tos",
            version: "1",
            accepted_at: "2026-12-08T09:00:00Z",
          },
        ],
      }),
    );
    const call = refusedOnce();
    await expect(afterConsent(call)).resolves.toBe("stored");
    expect(call).toHaveBeenCalledTimes(2);
    expect(posted).toEqual([{ document: "privacy", version: "1" }]);
  });

  it("with nothing to record the refusal stands and nothing is written", async () => {
    const posted = server(baseAccount({ age_band: null, consent: [] }));
    const refusal = new ApiError("consent_required", "Accept the terms", 403);
    const call = vi.fn().mockRejectedValue(refusal);
    await expect(afterConsent(call)).rejects.toBe(refusal);
    expect(call).toHaveBeenCalledTimes(1);
    expect(posted).toEqual([]);
  });

  it("passes any other refusal through without writing", async () => {
    const fetch = vi.fn();
    vi.stubGlobal("fetch", fetch);
    const refusal = new ApiError("template_required", "Pick a template", 409);
    await expect(afterConsent(() => Promise.reject(refusal))).rejects.toBe(
      refusal,
    );
    expect(fetch).not.toHaveBeenCalled();
  });
});
