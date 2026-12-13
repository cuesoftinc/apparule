// C116: the sign-in line is consent. A fresh web account records the terms
// and privacy notice once at sign-in, on the real API and in TEST_MODE, so
// its first capture or manual entry is never refused with consent_required.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { useEffect } from "react";
import { act, render, screen, waitFor } from "@testing-library/react";
import { baseAccount } from "@/components/dashboard/settings/settings-test-utils";
import type { Account } from "@/models";

const mockEnv = vi.hoisted(() => ({ testMode: false, turnstileSiteKey: "" }));
vi.mock("@/config/env", () => ({ env: mockEnv }));

import { AuthProvider, useAuth } from "./AuthContext";
import { getStore, resetStore } from "@/mocks/store";
import { GET as mockMe } from "@/app/api/mock/v1/me/route";
import {
  GET as mockConsentList,
  POST as mockConsent,
} from "@/app/api/mock/v1/consent/route";
import { POST as mockSessions } from "@/app/api/mock/v1/me/sessions/route";
import { resetConsentWrites } from "@/models/repositories/consent";
import { vaultRepo } from "@/models/repositories/vault-repo";

type Call = { method: string; path: string; body: unknown };

const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });

/** api/common as the web sees it: POST /me/sessions needs both documents. */
function fakeApi(
  account: Account,
  opts: {
    failConsent?: number;
    failDocument?: "tos" | "privacy";
    held?: boolean;
  } = {},
) {
  const calls: Call[] = [];
  const consent: Account["consent"] = [...account.consent];
  // A fresh visit: no session cookie yet, so the first /me is signed out.
  let visited = false;
  let failures = opts.failConsent ?? 0;
  // A document the server keeps failing until a test clears it.
  const control = { failDocument: opts.failDocument };
  const fetch = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = new URL(String(input), "http://localhost:3000");
    const method = init?.method ?? "GET";
    const body =
      typeof init?.body === "string" ? JSON.parse(init.body) : undefined;
    calls.push({ method, path: url.pathname, body });
    const has = (d: string) => consent.some((c) => c.document === d);
    switch (`${method} ${url.pathname}`) {
      case "GET /api/v1/me":
        if (!visited) {
          visited = true;
          return json({ error: { code: "unauthorized", message: "" } }, 401);
        }
        return json({ ...account, consent });
      case "POST /api/v1/consent": {
        if (opts.held) {
          return json(
            {
              error: {
                code: "forbidden",
                message: "held",
                details: { reason: "parent_consent_pending" },
              },
            },
            403,
          );
        }
        if (failures > 0 || body?.document === control.failDocument) {
          failures = Math.max(0, failures - 1);
          return json({ error: { code: "internal", message: "down" } }, 500);
        }
        const record = { ...body, accepted_at: "2026-12-08T10:00:00Z" };
        consent.push(record);
        return json(record, 201);
      }
      case "POST /api/v1/me/sessions":
        if (!has("tos") || !has("privacy")) {
          return json(
            {
              error: {
                code: "consent_required",
                message: "Accept the terms and privacy policy first",
              },
            },
            403,
          );
        }
        if (body?.method === "capture") {
          return json(
            {
              id: "sess-1",
              status: "awaiting_upload",
              upload: {
                ticket: "t",
                url: "/api/v1/uploads",
                fields: ["image_front", "image_side"],
                max_files: 2,
                max_bytes: 1,
                expires_at: "2026-12-08T11:00:00Z",
              },
            },
            201,
          );
        }
        return json(
          { id: "sess-2", status: "complete", measurements: [] },
          201,
        );
      case "POST /api/v1/uploads":
        return json({}, 202);
      case "GET /api/v1/sessions/sess-1":
        return json({ id: "sess-1", status: "pending_save", measurements: [] });
      default:
        return json(
          { error: { code: "not_found", message: url.pathname } },
          404,
        );
    }
  });
  vi.stubGlobal("fetch", fetch);
  const count = (method: string, path: string) =>
    calls.filter((c) => c.method === method && c.path === path).length;
  return { calls, consent, count, control };
}

const probe: { auth: ReturnType<typeof useAuth> | null } = { auth: null };
function Probe() {
  const auth = useAuth();
  useEffect(() => {
    probe.auth = auth;
  });
  return (
    <>
      <p data-testid="status">{auth.status}</p>
      <p data-testid="consent">
        {(auth.account?.consent ?? []).map((c) => c.document).join(",")}
      </p>
    </>
  );
}

async function signIn() {
  render(
    <AuthProvider>
      <Probe />
    </AuthProvider>,
  );
  await waitFor(() =>
    expect(screen.getByTestId("status")).not.toHaveTextContent("loading"),
  );
  await act(async () => {
    const result = mockEnv.testMode
      ? await probe.auth!.verifyEmailCode("kiki@example.com", "123456")
      : await probe.auth!.completeSignIn("session-token");
    expect(result.ok).toBe(true);
  });
  expect(screen.getByTestId("status")).toHaveTextContent("signed_in");
}

const fresh = (overrides: Partial<Account> = {}) =>
  baseAccount({ age_band: "18_plus", consent: [], ...overrides });

const photo = (name: string) => new File(["x"], name, { type: "image/jpeg" });

beforeEach(() => {
  resetConsentWrites();
  probe.auth = null;
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
  mockEnv.testMode = false;
});

describe("consent at sign-in on the real API", () => {
  it.each(["commercial", "open-source"])(
    "a fresh account records tos and privacy once, then captures and enters by hand (%s edition)",
    async (edition) => {
      vi.stubEnv("NEXT_PUBLIC_EDITION", edition);
      const api = fakeApi(fresh());
      await signIn();
      await waitFor(() =>
        expect(screen.getByTestId("consent")).toHaveTextContent("tos,privacy"),
      );
      expect(
        api.calls
          .filter((c) => c.path === "/api/v1/consent")
          .map((c) => c.body),
      ).toEqual([
        { document: "tos", version: "1" },
        { document: "privacy", version: "1" },
      ]);

      await act(async () => {
        await vaultRepo.createManualSession(
          { method: "manual", measurements: [{ name: "waist", value_cm: 70 }] },
          "key-manual",
        );
        await vaultRepo.createCaptureSession(
          photo("front.jpg"),
          photo("side.jpg"),
          168,
          "key-capture",
        );
      });
      // Each create went through on its first try: nothing was refused.
      expect(api.count("POST", "/api/v1/me/sessions")).toBe(2);
      expect(api.count("POST", "/api/v1/consent")).toBe(2);
    },
  );

  it("an account that already consented writes nothing", async () => {
    const api = fakeApi(
      fresh({
        consent: [
          {
            document: "tos",
            version: "1.0",
            accepted_at: "2026-01-01T00:00:00Z",
          },
          {
            document: "privacy",
            version: "1.0",
            accepted_at: "2026-01-01T00:00:00Z",
          },
        ],
      }),
    );
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(api.count("POST", "/api/v1/consent")).toBe(0);
  });

  it("a failed write never blocks sign-in, and the first manual entry records it", async () => {
    const api = fakeApi(fresh(), { failConsent: 1 });
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(screen.getByTestId("status")).toHaveTextContent("signed_in");
    expect(api.consent).toEqual([]);

    await act(async () => {
      await vaultRepo.createManualSession(
        { method: "manual", measurements: [{ name: "waist", value_cm: 70 }] },
        "key-retry",
      );
    });
    expect(api.consent.map((c) => c.document).sort()).toEqual([
      "privacy",
      "tos",
    ]);
    // Refused once for consent, then sent again with the same key.
    const creates = api.calls.filter((c) => c.path === "/api/v1/me/sessions");
    expect(creates).toHaveLength(2);
  });

  it("a capture refused with consent_required records both documents and is sent again", async () => {
    const api = fakeApi(fresh(), { failConsent: 1 });
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(api.consent).toEqual([]);

    let session: { status: string } | undefined;
    await act(async () => {
      session = await vaultRepo.createCaptureSession(
        photo("front.jpg"),
        photo("side.jpg"),
        168,
        "key-capture-retry",
      );
    });
    expect(session?.status).toBe("pending_save");
    expect(api.consent.map((c) => c.document).sort()).toEqual([
      "privacy",
      "tos",
    ]);
    const creates = api.calls.filter((c) => c.path === "/api/v1/me/sessions");
    expect(creates.map((c) => c.body)).toEqual([
      { method: "capture", input_height_cm: 168 },
      { method: "capture", input_height_cm: 168 },
    ]);
  });

  it("a capture after a half-written consent records only the missing document", async () => {
    const api = fakeApi(fresh(), { failDocument: "privacy" });
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(api.consent.map((c) => c.document)).toEqual(["tos"]);

    api.control.failDocument = undefined;
    await act(async () => {
      await vaultRepo.createCaptureSession(
        photo("front.jpg"),
        photo("side.jpg"),
        168,
        "key-capture-half",
      );
    });
    // tos is written once in all: the capture's retry adds privacy only.
    const written = api.calls
      .filter((c) => c.method === "POST" && c.path === "/api/v1/consent")
      .map((c) => (c.body as { document: string }).document);
    expect(written.filter((d) => d === "tos")).toHaveLength(1);
    expect(written.at(-1)).toBe("privacy");
    expect(api.consent.map((c) => c.document)).toEqual(["tos", "privacy"]);
    expect(api.count("POST", "/api/v1/me/sessions")).toBe(2);
  });

  it("a held 13 to 17 account records nothing", async () => {
    const api = fakeApi(
      fresh({
        age_band: "13_17",
        parent_consent: {
          state: "pending",
          parent_email: "mum@example.com",
          sent_at: null,
          expires_at: null,
          expired: false,
        },
      }),
      { held: true },
    );
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(api.count("POST", "/api/v1/consent")).toBe(0);
  });

  it("an account that has not answered the age step records only after it", async () => {
    const api = fakeApi(fresh({ age_band: null }));
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(api.count("POST", "/api/v1/consent")).toBe(0);

    // The age step answers 18 or over and re-reads the account.
    api.calls.length = 0;
    const answered = fresh();
    vi.mocked(fetch).mockImplementationOnce(async () => json(answered));
    await act(async () => {
      await probe.auth!.refreshAccount();
    });
    await waitFor(() =>
      expect(screen.getByTestId("consent")).toHaveTextContent("tos,privacy"),
    );
    expect(api.count("POST", "/api/v1/consent")).toBe(2);
  });
});

describe("consent at sign-in in TEST_MODE", () => {
  /** Routes the web's requests to the in-app mock server's handlers. */
  function mockServer(
    control: { consentDown: boolean } = { consentDown: false },
  ) {
    const paths: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(String(input), "http://localhost:3000");
        const method = init?.method ?? "GET";
        paths.push(`${method} ${url.pathname}`);
        // The browser sets a form's content type; jsdom's FormData cannot ride
        // a Node Request, so the handler reads the same form object.
        const form = init?.body instanceof FormData ? init.body : null;
        const request = new Request(url, {
          method,
          headers: {
            ...(init?.headers as Record<string, string>),
            ...(form
              ? { "content-type": "multipart/form-data; boundary=x" }
              : {}),
          },
          body: form ? undefined : init?.body,
        });
        if (form) Object.assign(request, { formData: async () => form });
        switch (`${method} ${url.pathname}`) {
          case "GET /api/mock/v1/me":
            return mockMe(request);
          case "GET /api/mock/v1/consent":
            return mockConsentList(request);
          case "POST /api/mock/v1/consent":
            if (control.consentDown) {
              return json(
                { error: { code: "internal", message: "down" } },
                500,
              );
            }
            return mockConsent(request);
          case "POST /api/mock/v1/me/sessions":
            return mockSessions(request);
          default:
            return json({ error: { code: "not_found", message: "" } }, 404);
        }
      }),
    );
    return paths;
  }

  beforeEach(() => {
    mockEnv.testMode = true;
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
    resetStore();
    const kiki = getStore().accountByUsername("kiki.adeyemi");
    kiki.consent = [];
    kiki.age_band = "18_plus";
  });

  it("the mock refuses a fresh account's manual entry and capture with consent_required", () => {
    const store = getStore();
    const refused = (run: () => unknown) => {
      try {
        run();
      } catch (error) {
        return (error as { code?: string }).code;
      }
      return "stored";
    };
    expect(
      refused(() =>
        store.createManualSession("kiki.adeyemi", {
          measurements: [{ name: "waist", value_cm: 70 }],
        }),
      ),
    ).toBe("consent_required");
    expect(
      refused(() =>
        store.createCaptureSession("kiki.adeyemi", {
          input_height_cm: 168,
          filenameFront: "front.jpg",
          filenameSide: "side.jpg",
        }),
      ),
    ).toBe("consent_required");
    store.recordConsent("kiki.adeyemi", "tos", "1");
    store.recordConsent("kiki.adeyemi", "privacy", "1");
    expect(
      refused(() =>
        store.createManualSession("kiki.adeyemi", {
          measurements: [{ name: "waist", value_cm: 70 }],
        }),
      ),
    ).toBe("stored");
  });

  it("a fresh account records consent at sign-in, then captures and enters by hand", async () => {
    const paths = mockServer();
    await signIn();
    await waitFor(() =>
      expect(screen.getByTestId("consent")).toHaveTextContent("tos,privacy"),
    );
    expect(
      getStore()
        .consentFor("kiki.adeyemi")
        .map((c) => [c.document, c.version]),
    ).toEqual([
      ["tos", "1"],
      ["privacy", "1"],
    ]);
    await act(async () => {
      await vaultRepo.createManualSession(
        { method: "manual", measurements: [{ name: "waist", value_cm: 70 }] },
        "key-mock-manual",
      );
      await vaultRepo.createCaptureSession(
        photo("front.jpg"),
        photo("side.jpg"),
        168,
        "key-mock-capture",
      );
    });
    expect(
      paths.filter((p) => p === "POST /api/mock/v1/me/sessions"),
    ).toHaveLength(2);
    expect(paths.filter((p) => p === "POST /api/mock/v1/consent")).toHaveLength(
      2,
    );
  });

  it("a capture the mock refuses with consent_required records both documents and is sent again", async () => {
    const control = { consentDown: true };
    const paths = mockServer(control);
    await signIn();
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(getStore().consentFor("kiki.adeyemi")).toEqual([]);

    control.consentDown = false;
    await act(async () => {
      await vaultRepo.createCaptureSession(
        photo("front.jpg"),
        photo("side.jpg"),
        168,
        "key-mock-capture-retry",
      );
    });
    expect(
      getStore()
        .consentFor("kiki.adeyemi")
        .map((c) => c.document)
        .sort(),
    ).toEqual(["privacy", "tos"]);
    expect(
      paths.filter((p) => p === "POST /api/mock/v1/me/sessions"),
    ).toHaveLength(2);
  });

  it("the mock refuses consent from a held account, as the API does", () => {
    const kiki = getStore().accountByUsername("kiki.adeyemi");
    kiki.age_band = "13_17";
    kiki.parent_consent = {
      state: "pending",
      parent_email: "mum@example.com",
      sent_at: null,
      expires_at: null,
      expired: false,
    };
    expect(() => getStore().recordConsent("kiki.adeyemi", "tos", "1")).toThrow(
      /parent or guardian/,
    );
  });
});
