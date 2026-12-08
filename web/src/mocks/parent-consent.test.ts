// The TEST_MODE parent consent mirrors the API's rules.
import { describe, expect, it } from "vitest";
import { MockStore } from "./store";
import {
  PARENT_CONSENT_FIXTURES,
  parentConsentAs,
} from "./parent-consent-fixtures";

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

describe("mock notices for a held account", () => {
  it("lists only the parent approval notices until a parent approves", () => {
    const store = new MockStore();
    const me = store.me("kiki.adeyemi");
    const before = store.notificationsFor(me.username).length;
    expect(before).toBeGreaterThan(0);
    store.setAgeBand(me.username, {
      band: "13_17",
      parent_consent: true,
      parent_email: "mum@example.com",
    });
    store.notifications.push({
      id: "pc-1",
      account_id: store.accountByUsername(me.username).id,
      kind: "parent_consent_declined",
      payload_ref: me.username,
      text: "Your parent or guardian declined your account.",
      actor: null,
      thumb_url: null,
      read_at: null,
      created_at: new Date().toISOString(),
    } as (typeof store.notifications)[number]);
    expect(store.notificationsFor(me.username).map((n) => n.kind)).toEqual([
      "parent_consent_declined",
    ]);
    store.accountByUsername(me.username).parent_consent!.state = "approved";
    expect(store.notificationsFor(me.username).length).toBe(before + 1);
  });
});

// GET /me (accounts.go parentConsentOf) sends expires_at only for a link no
// parent answered; a declined or approved account has none, and a forgotten
// address is null. The TEST_MODE hold states follow it.
describe("parent consent fixtures", () => {
  it.each(PARENT_CONSENT_FIXTURES)(
    "%s is shaped as GET /me sends it",
    (kind) => {
      const c = parentConsentAs(kind);
      const answered = c.state === "approved" || c.state === "declined";
      expect(c.expires_at === null).toBe(answered);
      if (answered) expect(c.expired).toBe(false);
      expect(c.parent_email === null).toBe(kind === "forgotten");
      expect(c.declined_by !== null).toBe(
        kind === "declined" || kind === "asked-again",
      );
      const store = new MockStore();
      const me = store.me("kiki.adeyemi");
      expect(
        store.setParentConsentAs(me.username, kind).parent_consent,
      ).toEqual(c);
      // The answer or the expiry comes with its notice, as the API writes it.
      const want = {
        approved: "parent_consent_approved",
        declined: "parent_consent_declined",
        expired: "parent_consent_expired",
      }[kind as string];
      const kinds = store
        .notificationsFor(me.username)
        .filter((n) => n.kind.startsWith("parent_consent_"))
        .map((n) => n.kind);
      expect(kinds).toEqual(want ? [want] : []);
    },
  );
});
