// @vitest-environment node
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { ModelsStore } from "./models-store";
import { resetStore } from "./store";
import { modelTagsFor } from "./model-tags";

const NOW = Date.parse("2026-12-06T10:00:00Z");
const DAY = 86_400_000;
const day = (n: number) => new Date(NOW + n * DAY).toISOString().slice(0, 10);
const URL_ALL = new URL("http://mock/");
let store: ModelsStore;

beforeEach(() => {
  resetStore();
  store = new ModelsStore(() => NOW);
});

const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return `${e.status} ${e.code}`;
    throw e;
  }
  return "ok";
};

describe("models store: roles", () => {
  it("turns roles on and off and lists them", () => {
    expect(store.rolesOf("kiki.adeyemi")).toEqual([]);
    expect(store.enableRole("kiki.adeyemi", "organiser")).toEqual([
      "organiser",
    ]);
    expect(store.enableRole("kiki.adeyemi", "model")).toEqual([
      "model",
      "organiser",
    ]);
    expect(store.disableRole("kiki.adeyemi", "organiser")).toEqual(["model"]);
  });

  it("refuses the organiser role for a 13 to 17 account, never the model role", async () => {
    const { getStore } = await import("./store");
    getStore().accountByUsername("kiki.adeyemi").age_band = "13_17";
    expect(code(() => store.enableRole("kiki.adeyemi", "organiser"))).toBe(
      "403 age_band",
    );
    expect(store.enableRole("kiki.adeyemi", "model")).toEqual(["model"]);
  });
});

describe("models store: discovery", () => {
  it("lists adult models by name and narrows by search", () => {
    const all = store.list("amara.designs", {}, URL_ALL).items;
    expect(all.length).toBeGreaterThan(5);
    const found = store.list("amara.designs", { q: "bridal" }, URL_ALL).items;
    expect(found.map((m) => m.person.username)).toEqual(["funmi.b"]);
  });

  it("never lists or opens a minor", () => {
    const names = store
      .list("amara.designs", {}, URL_ALL)
      .items.map((m) => m.person.username);
    expect(names).not.toContain("dami.junior");
    expect(code(() => store.get("amara.designs", "dami.junior"))).toBe(
      "404 not_found",
    );
    expect(
      code(() =>
        store.createBooking("amara.designs", "dami.junior", {
          starts_on: day(5),
        }),
      ),
    ).toBe("404 not_found");
  });

  it("flags a model who is not taking bookings and keeps them listed", () => {
    const row = store
      .list("amara.designs", { q: "emeka" }, URL_ALL)
      .items.find((m) => m.person.username === "emeka.u");
    expect(row?.bookable).toBe(false);
    expect(store.get("amara.designs", "emeka.u").my_booking_open).toBe(false);
  });

  it("opens the booking only for an adult designer or organiser", () => {
    expect(store.get("amara.designs", "ada.eze").my_booking_open).toBe(true);
    expect(store.get("kiki.adeyemi", "ada.eze").my_booking_open).toBe(false);
    store.enableRole("kiki.adeyemi", "organiser");
    expect(store.get("kiki.adeyemi", "ada.eze").my_booking_open).toBe(true);
  });

  it("counts walks, shoots and tagged looks", () => {
    const ada = store.get("amara.designs", "ada.eze");
    expect(ada.walks_count + ada.shoots_count).toBe(ada.portfolio.length);
    expect(ada.tagged_posts_count).toBe(2);
    expect(ada.sizes.bust_cm).toBe(86);
  });
});

describe("models store: bookings", () => {
  it("refuses dates that overlap an accepted booking with date_taken", () => {
    expect(
      code(() =>
        store.createBooking("maisonbisi", "ada.eze", {
          starts_on: day(19),
          ends_on: day(21),
        }),
      ),
    ).toBe("409 date_taken");
    expect(
      code(() =>
        store.createBooking("maisonbisi", "ada.eze", { starts_on: day(40) }),
      ),
    ).toBe("ok");
  });

  it("refuses a past date, a reversed range, a duplicate and a non-booker", () => {
    expect(
      code(() =>
        store.createBooking("amara.designs", "tola.mak", {
          starts_on: day(-3),
        }),
      ),
    ).toBe("422 date_in_past");
    expect(
      code(() =>
        store.createBooking("amara.designs", "tola.mak", {
          starts_on: day(9),
          ends_on: day(8),
        }),
      ),
    ).toBe("422 validation_failed");
    store.createBooking("amara.designs", "tola.mak", { starts_on: day(9) });
    expect(
      code(() =>
        store.createBooking("amara.designs", "tola.mak", { starts_on: day(9) }),
      ),
    ).toBe("409 booking_exists");
    expect(
      code(() =>
        store.createBooking("kiki.adeyemi", "tola.mak", { starts_on: day(9) }),
      ),
    ).toBe("403 booker_required");
    expect(
      code(() =>
        store.createBooking("amara.designs", "emeka.u", { starts_on: day(9) }),
      ),
    ).toBe("409 not_bookable");
  });

  it("lets the model accept or decline once, and re-checks overlap on accept", () => {
    const first = store.createBooking("amara.designs", "tola.mak", {
      starts_on: day(50),
      ends_on: day(52),
      rate_offer_minor: 5_000_00,
      currency: "GBP",
    });
    const second = store.createBooking("maisonbisi", "tola.mak", {
      starts_on: day(51),
    });
    expect(first.state).toBe("pending");
    expect(code(() => store.respond("amara.designs", first.id, true))).toBe(
      "403 forbidden",
    );
    expect(store.respond("tola.mak", first.id, true).state).toBe("accepted");
    expect(code(() => store.respond("tola.mak", first.id, true))).toBe(
      "409 conflict",
    );
    expect(code(() => store.respond("tola.mak", second.id, true))).toBe(
      "409 date_taken",
    );
    expect(store.respond("tola.mak", second.id, false).state).toBe("declined");
  });

  it("lets the requester or the model cancel and frees the dates", () => {
    const b = store.createBooking("amara.designs", "tola.mak", {
      starts_on: day(60),
    });
    store.respond("tola.mak", b.id, true);
    expect(code(() => store.cancel("maisonbisi", b.id))).toBe("403 forbidden");
    expect(store.cancel("amara.designs", b.id).state).toBe("cancelled");
    expect(
      code(() =>
        store.createBooking("maisonbisi", "tola.mak", { starts_on: day(60) }),
      ),
    ).toBe("ok");
  });

  it("lists the inbox by side and state", () => {
    const asModel = store.myBookings("ada.eze", "model", null, URL_ALL).items;
    expect(asModel.map((b) => b.state).sort()).toEqual(["accepted", "pending"]);
    const asRequester = store.myBookings(
      "amara.designs",
      "requester",
      null,
      URL_ALL,
    ).items;
    expect(
      asRequester.every((b) => b.requester.username === "amara.designs"),
    ).toBe(true);
    expect(
      store.myBookings("ada.eze", "model", "pending", URL_ALL).items,
    ).toHaveLength(1);
  });
});

describe("models store: tags", () => {
  it("replaces the tag set for the author and shows it on the post", () => {
    store.setTags("amara.designs", "post-ankara-gown", ["tola.mak"]);
    expect(modelTagsFor("post-ankara-gown").map((p) => p.username)).toEqual([
      "tola.mak",
    ]);
  });

  it("allows five models and refuses a sixth", () => {
    const five = ["ada.eze", "funmi.b", "chidi.n", "zainab.k", "tola.mak"];
    expect(
      store.setTags("amara.designs", "post-ankara-gown", five),
    ).toHaveLength(5);
    expect(
      code(() =>
        store.setTags("amara.designs", "post-ankara-gown", [
          ...five,
          "lola.adebayo",
        ]),
      ),
    ).toBe("422 too_many_tags");
  });

  it("refuses non-authors, non-models and minors", () => {
    expect(
      code(() => store.setTags("tunde.o", "post-ankara-gown", ["ada.eze"])),
    ).toBe("403 forbidden");
    expect(
      code(() =>
        store.setTags("amara.designs", "post-ankara-gown", ["kiki.adeyemi"]),
      ),
    ).toBe("422 not_a_model");
    expect(
      code(() =>
        store.setTags("amara.designs", "post-ankara-gown", ["dami.junior"]),
      ),
    ).toBe("422 minor_model");
  });

  it("lets a tagged model remove their own tag", () => {
    store.removeOwnTag("ada.eze", "post-ankara-gown");
    expect(modelTagsFor("post-ankara-gown").map((p) => p.username)).toEqual([
      "funmi.b",
    ]);
    expect(code(() => store.removeOwnTag("ada.eze", "post-ankara-gown"))).toBe(
      "404 not_found",
    );
  });

  it("lists the looks a model is tagged in", () => {
    const page = store.taggedPosts("amara.designs", "ada.eze", URL_ALL);
    expect(page.items.map((p) => p.id).sort()).toEqual([
      "post-ankara-gown",
      "post-runway-orange",
    ]);
  });
});

describe("models store: own profile", () => {
  it("needs the model role, saves and validates height", () => {
    expect(code(() => store.mine("kiki.adeyemi"))).toBe("403 model_required");
    store.enableRole("kiki.adeyemi", "model");
    const saved = store.saveMine("kiki.adeyemi", {
      headline: "Runway",
      bio: "",
      height_cm: 170,
      sizes: { dress: "8" },
      city: "Lagos",
      bookable: true,
      rate_note: "",
    });
    expect(saved.height_cm).toBe(170);
    expect(
      code(() => store.saveMine("kiki.adeyemi", { ...saved, height_cm: 90 })),
    ).toBe("422 validation_failed");
  });

  it("adds and removes portfolio items", () => {
    store.enableRole("kiki.adeyemi", "model");
    const item = store.addPortfolio("kiki.adeyemi", {
      kind: "walk",
      title: "Show",
      occurred_on: "2026-11-01",
    });
    expect(store.mine("kiki.adeyemi").portfolio).toHaveLength(1);
    store.removePortfolio("kiki.adeyemi", item.id);
    expect(store.mine("kiki.adeyemi").portfolio).toHaveLength(0);
    expect(
      code(() =>
        store.addPortfolio("kiki.adeyemi", {
          kind: "walk",
          title: "",
          occurred_on: "x",
        }),
      ),
    ).toBe("422 validation_failed");
  });
});
