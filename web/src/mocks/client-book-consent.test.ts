// The mock's consent by link follows the API: ask, answer once, gate, delete on no.
import { beforeEach, describe, expect, it } from "vitest";
import { resetStore } from "./store";
import type { MockStore } from "./store";

let store: MockStore;
const designer = "amara.designs";
const answer = (over: Record<string, string> = {}) => ({
  decision: "agree",
  text_version: "1",
  age_band: "18_plus",
  answered_by: "self",
  ...over,
});

beforeEach(() => {
  store = resetStore();
});

function firstClient() {
  const first = store.clientBook
    .list(designer, "", "name")
    .find((c) => c.name === "Zainab Bello")!;
  return store.clientBook.detail(designer, first.id);
}

describe("mock consent by link", () => {
  it("gates measuring until the client agrees, and agrees once", () => {
    const c = firstClient();
    expect(c.consent).toBeNull();
    store.clientBook.askConsent(designer, c.id, { measures: ["bust"] });
    expect(store.clientBook.detail(designer, c.id).consent?.state).toBe(
      "pending",
    );
    expect(() => store.clientBook.target(designer, c.id)).toThrow(
      expect.objectContaining({ code: "client_consent_required", status: 409 }),
    );

    const token = [
      ...(
        store.clientBook as never as { consents: Map<string, unknown> }
      ).consents.keys(),
    ][0]!;
    expect(store.clientBook.consentView(token).state).toBe("open");
    expect(store.clientBook.consentDecide(token, answer()).state).toBe(
      "granted",
    );
    expect(() => store.clientBook.consentDecide(token, answer())).toThrow(
      expect.objectContaining({ code: "consent_already_decided" }),
    );
    expect(store.clientBook.target(designer, c.id).id).toBe(c.id);
    expect(store.clientBook.detail(designer, c.id).consent?.state).toBe(
      "granted",
    );
  });

  it("deletes what the designer holds on a withdrawal and on a no", () => {
    const c = firstClient();
    expect(c.session_count).toBeGreaterThan(0);
    const demo = "demo-consent";
    store.clientBook.consentView(demo);
    store.clientBook.consentDecide(demo, answer());
    store.clientBook.consentDecide(demo, { decision: "withdraw" });
    const after = store.clientBook.detail(designer, c.id);
    expect(after.session_count).toBe(0);
    expect(after.consent?.state).toBe("withdrawn");
    expect(() =>
      store.clientBook.askConsent(designer, c.id, { measures: ["bust"] }),
    ).toThrow(expect.objectContaining({ code: "consent_cooling_off" }));
  });

  it("holds the age rules and a stranger's client", () => {
    const demo = "demo-consent";
    store.clientBook.consentView(demo);
    expect(() =>
      store.clientBook.consentDecide(demo, answer({ age_band: "under_13" })),
    ).toThrow(expect.objectContaining({ code: "consent_age_not_allowed" }));
    expect(() =>
      store.clientBook.consentDecide(demo, answer({ age_band: "13_17" })),
    ).toThrow(expect.objectContaining({ code: "validation_failed" }));
    expect(() =>
      store.clientBook.consentDecide(demo, answer({ text_version: "0" })),
    ).toThrow(expect.objectContaining({ code: "consent_text_changed" }));
    expect(() => store.clientBook.consentView("nope")).toThrow(
      expect.objectContaining({ status: 404 }),
    );
    const c = firstClient();
    expect(() =>
      store.clientBook.askConsent("kiki.adeyemi", c.id, { measures: ["bust"] }),
    ).toThrow();
  });
});
