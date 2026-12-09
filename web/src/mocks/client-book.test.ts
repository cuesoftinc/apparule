// The TEST_MODE client book answers as api/common does: a book is its
// designer's alone, a share is read only while active, a re-measure follows,
// a revoke ends the reads.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { resetStore } from "./store";
import type { MockStore } from "./store";

let store: MockStore;
beforeEach(() => {
  store = resetStore();
});

const code = (fn: () => unknown): string | null => {
  try {
    fn();
    return null;
  } catch (e) {
    return e instanceof MockApiError ? `${e.status} ${e.code}` : String(e);
  }
};

describe("the book is private to its designer", () => {
  it("lists only the caller's clients and refuses a shopper", () => {
    const book = store.clientBook;
    expect(book.list("amara.designs", "", "").length).toBeGreaterThan(4);
    expect(book.list("tunde.o", "", "")).toEqual([]);
    expect(code(() => book.list("kiki.adeyemi", "", ""))).toBe(
      "403 designer_profile_required",
    );
  });

  it("answers another designer's client as missing, for every verb", () => {
    const book = store.clientBook;
    const id = book.list("amara.designs", "Zainab", "")[0]!.id;
    expect(code(() => book.detail("tunde.o", id))).toBe("404 not_found");
    expect(code(() => book.update("tunde.o", id, { name: "X" }))).toBe(
      "404 not_found",
    );
    expect(code(() => book.remove("tunde.o", id))).toBe("404 not_found");
    expect(code(() => book.requestShare("tunde.o", id, "kiki.adeyemi"))).toBe(
      "404 not_found",
    );
    expect(
      store.sessionVisible(
        store.sessions.find((s) => s.customer_id === id)!,
        store.accountByUsername("tunde.o"),
      ),
    ).toBe(false);
    expect(
      store.sessionVisible(
        store.sessions.find((s) => s.customer_id === id)!,
        store.accountByUsername("amara.designs"),
      ),
    ).toBe(true);
  });
});

describe("search and sort", () => {
  it("matches name or contact, and sorts four ways", () => {
    const book = store.clientBook;
    expect(book.list("amara.designs", "ZAIN", "").map((c) => c.name)).toEqual([
      "Zainab Bello",
    ]);
    expect(book.list("amara.designs", "ngozi.okafor@", "").length).toBe(1);
    expect(book.list("amara.designs", "", "").map((c) => c.name)).toEqual(
      [...book.list("amara.designs", "", "").map((c) => c.name)].sort((a, b) =>
        a.toLowerCase().localeCompare(b.toLowerCase()),
      ),
    );
    const measured = book.list("amara.designs", "", "measured");
    expect(measured[0]!.measured_at! >= measured[1]!.measured_at!).toBe(true);
    expect(measured.at(-1)!.measured_at).toBeNull();
    expect(
      book.list("amara.designs", "", "orders")[0]!.order_count,
    ).toBeGreaterThan(1);
    expect(code(() => book.list("amara.designs", "", "bogus"))).toBe(
      "422 validation_failed",
    );
  });
});

describe("a shared client", () => {
  it("is read while the share is active, follows a re-measure, and stops on revoke", () => {
    const book = store.clientBook;
    const kiki = book.list("amara.designs", "Kiki", "")[0]!;
    expect(kiki.share?.status).toBe("active");
    const before = book.detail("amara.designs", kiki.id);
    expect(before.sessions.every((s) => s.source === "shared")).toBe(true);
    expect(before.latest.length).toBeGreaterThan(3);
    expect(before.orders.length).toBeGreaterThan(1);

    store.createManualSession("kiki.adeyemi", {
      measurements: [{ name: "waist", value_cm: 61.5 }],
    });
    const after = book.detail("amara.designs", kiki.id);
    expect(after.latest.find((m) => m.name === "waist")?.value_cm).toBe(61.5);

    const share = book.myShares("kiki.adeyemi")[0]!;
    expect(code(() => book.revoke("zainab", share.id))).toBe("404 not_found");
    book.revoke("kiki.adeyemi", share.id);
    const ended = book.detail("amara.designs", kiki.id);
    expect(ended.share?.status).toBe("revoked");
    expect(ended.latest).toEqual([]);
    expect(ended.sessions).toEqual([]);
    expect(ended.orders).toEqual([]);
  });

  it("needs the client to agree before anything is read", () => {
    const book = store.clientBook;
    const made = book.create("tunde.o", { name: "Kiki at the shop" });
    const asked = book.requestShare("tunde.o", made.id, "kiki.adeyemi");
    expect(asked.share?.status).toBe("pending");
    expect(asked.sessions).toEqual([]);
    expect(
      code(() => book.requestShare("tunde.o", made.id, "eniola.stitches")),
    ).toBe("409 already_linked");
    const mine = book
      .myShares("kiki.adeyemi")
      .find((s) => s.status === "pending")!;
    expect(mine.requested_by).toBe("designer");
    expect(book.detail("tunde.o", made.id).latest).toEqual([]);
    expect(book.accept("kiki.adeyemi", mine.id).status).toBe("active");
    expect(
      book
        .detail("tunde.o", made.id)
        .sessions.some((s) => s.source === "shared"),
    ).toBe(true);
    expect(book.stopShare("tunde.o", made.id).share?.status).toBe("revoked");
    const kinds = store.notifications
      .filter(
        (n) => n.account_id === store.accountByUsername("kiki.adeyemi").id,
      )
      .map((n) => n.kind);
    expect(kinds).toContain("measurement_share_request");
    expect(kinds).toContain("measurement_share_revoked");
    expect(book.detail("tunde.o", made.id).sessions).toEqual([]);
  });

  it("puts a client who shares first in the designer's book once", () => {
    const book = store.clientBook;
    const before = book.list("tunde.o", "", "").length;
    const a = book.shareWith("kiki.adeyemi", "tunde.o");
    const b = book.shareWith("kiki.adeyemi", "@tunde.o");
    expect(b.id).toBe(a.id);
    expect(book.list("tunde.o", "", "").length).toBe(before + 1);
    expect(code(() => book.shareWith("kiki.adeyemi", "kiki.adeyemi"))).toBe(
      "422 validation_failed",
    );
  });
});

describe("measuring a client", () => {
  it("keeps a capture's weight with the client's session and refuses a bad one", () => {
    const book = store.clientBook;
    const zainab = book.list("amara.designs", "Zainab", "")[0]!;
    const client = book.target("amara.designs", zainab.id);
    expect(code(() => book.checkWeight(10))).toBe("422 validation_failed");
    const session = store.createCaptureSession(
      "amara.designs",
      { input_height_cm: 170, filenameFront: "", filenameSide: "" },
      { id: client.id, template: client.template },
    );
    book.setWeight(session.id, 68.25);
    const detail = book.detail("amara.designs", zainab.id);
    const row = detail.sessions.find((s) => s.id === session.id)!;
    expect(row.input_weight_kg).toBe(68.3);
    expect(row.source).toBe("tailor");
    expect(
      store.sessionsFor("amara.designs").some((s) => s.id === session.id),
    ).toBe(false);
  });
});
