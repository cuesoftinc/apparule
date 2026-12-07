// The TEST_MODE parent consent mirrors the API's rules.
import { describe, expect, it } from "vitest";
import { MockStore } from "./store";

describe("mock parent consent", () => {
  it("13 to 17 waits with the parent's address; the own address is refused", () => {
    const store = new MockStore();
    const me = store.me("kiki.adeyemi");
    expect(() =>
      store.setAgeBand(me.username, {
        band: "13_17",
        parent_consent: true,
        parent_email: me.email,
      }),
    ).toThrow(/not your own/);
    const teen = store.setAgeBand(me.username, {
      band: "13_17",
      parent_consent: true,
      parent_email: "Mum@Example.com",
    });
    expect(teen.parent_consent).toMatchObject({
      state: "pending",
      parent_email: "mum@example.com",
    });
    expect(() => store.setAgeBand(me.username, { band: "18_plus" })).toThrow(
      /can't be raised/,
    );
  });

  it("after a decline only that parent can be asked again", () => {
    const store = new MockStore();
    const me = store.me("kiki.adeyemi");
    store.setAgeBand(me.username, {
      band: "13_17",
      parent_consent: true,
      parent_email: "mum@example.com",
    });
    const account = store.accountByUsername(me.username);
    account.parent_consent = {
      ...account.parent_consent!,
      state: "declined",
      declined_by: "mum@example.com",
    };
    expect(() =>
      store.sendParentConsent(me.username, "aunt@example.com"),
    ).toThrow(/Only they can be asked again/);
    expect(
      store.sendParentConsent(me.username, "Mum@example.com").parent_consent,
    ).toMatchObject({ state: "pending", declined_by: "mum@example.com" });
  });

  it("the wrong-account link is refused as the child's own", () => {
    const store = new MockStore();
    expect(() => store.consentLink("demo-self")).toThrow(/parent or guardian/);
  });

  it("a link answers once", () => {
    const store = new MockStore();
    expect(store.decideConsentLink("demo-pending", "approve").state).toBe(
      "approved",
    );
    expect(() => store.decideConsentLink("demo-pending", "decline")).toThrow(
      /already been used/,
    );
    expect(() => store.decideConsentLink("demo-expired", "approve")).toThrow(
      /expired/,
    );
    expect(() => store.consentLink("forged")).toThrow(/Not found/);
  });
});
