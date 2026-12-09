// The mock API of press and buyer accounts behaves like the real one.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { resetModelsStore } from "./models-store";
import { resetTradeStore, type TradeStore } from "./trade-store";

let store: TradeStore;
const actor = "kiki.adeyemi";
const call = (
  method: string,
  path: string,
  body: Record<string, unknown> = {},
  as = actor,
) => store.route(method, path, as, body);
const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return `${e.status} ${e.code}`;
    throw e;
  }
  return "no error";
};

beforeEach(() => {
  resetModelsStore();
  store = resetTradeStore();
});

describe("press", () => {
  it("is off until a profile is saved, then carries the role", () => {
    expect(code(() => call("GET", "me/press-profile"))).toBe(
      "403 press_required",
    );
    expect(code(() => call("PUT", "me/press-profile", { outlet: " " }))).toBe(
      "422 validation_failed",
    );
    const saved = call("PUT", "me/press-profile", { outlet: "Vogue Africa" })!
      .body as { verification: { status: string } };
    expect(saved.verification.status).toBe("unverified");
    expect(call("GET", "me/press-profile")!.status).toBe(200);
  });

  it("asks for verification once and cancels it when the outlet changes", () => {
    call("PUT", "me/press-profile", { outlet: "Vogue Africa" });
    expect(code(() => call("POST", "me/press-profile/verification", {}))).toBe(
      "422 validation_failed",
    );
    call("POST", "me/press-profile/verification", { note: "staff page" });
    expect(
      code(() =>
        call("POST", "me/press-profile/verification", { note: "again" }),
      ),
    ).toBe("409 verification_not_open");
    const changed = call("PUT", "me/press-profile", {
      outlet: "Another Paper",
    })!.body as { verification: { status: string } };
    expect(changed.verification.status).toBe("unverified");
  });

  it("requests a pass, answers it once and lists it", () => {
    call("PUT", "me/press-profile", { outlet: "Vogue Africa" });
    const made = call("POST", "events/ev-1/accreditations", {
      note: "March issue",
    })!.body as { id: string; pass_code: string | null };
    expect(made.pass_code).toBeNull();
    const approved = call("POST", `accreditations/${made.id}/approve`)!
      .body as { pass_code: string };
    expect(approved.pass_code).toMatch(/^PRESS-/);
    expect(code(() => call("POST", `accreditations/${made.id}/decline`))).toBe(
      "409 accreditation_not_requested",
    );
    expect(
      (call("GET", "me/accreditations")!.body as { items: unknown[] }).items,
    ).toHaveLength(1);
  });

  it("holds early access for verified press", () => {
    call("PUT", "me/press-profile", { outlet: "Vogue Africa" });
    expect(code(() => call("GET", "press/replays"))).toBe("403 forbidden");
  });
});

describe("buyers and wholesale", () => {
  it("opens a collection to buyers once the designer turns wholesale on", () => {
    call("PUT", "me/buyer-profile", {
      store_name: "Zuri Boutique",
      store_type: "boutique",
    });
    expect(code(() => call("GET", "designers/maker/wholesale"))).toBe(
      "404 not_found",
    );
    call(
      "PUT",
      "me/wholesale",
      { enabled: true, min_order_units: 5, lead_time_days: 21 },
      "maker",
    );
    const view = call("GET", "designers/maker/wholesale")!.body as {
      prices_locked: boolean;
    };
    expect(view.prices_locked).toBe(true);
  });

  it("runs an inquiry thread between the two parties only", () => {
    call("PUT", "me/buyer-profile", {
      store_name: "Zuri Boutique",
      store_type: "boutique",
    });
    call("PUT", "me/wholesale", { enabled: true }, "maker");
    const made = call("POST", "designers/maker/wholesale-inquiries", {
      subject: "Line sheet",
      message: "Minimums?",
    })!.body as { id: string };
    expect(
      code(() => call("GET", `wholesale-inquiries/${made.id}`, {}, "stranger")),
    ).toBe("404 not_found");
    expect(
      code(() =>
        call("POST", `wholesale-inquiries/${made.id}/messages`, {
          body: "quote",
          quote: { min_units: 3 },
        }),
      ),
    ).toBe("403 forbidden");
    call(
      "POST",
      `wholesale-inquiries/${made.id}/messages`,
      {
        body: "Five pieces.",
        quote: {
          min_units: 5,
          unit_price_minor: 100,
          currency: "NGN",
          lead_time_days: 21,
        },
      },
      "maker",
    );
    const thread = call("GET", `wholesale-inquiries/${made.id}`, {}, "maker")!
      .body as { as: string; messages: unknown[] };
    expect(thread.as).toBe("designer");
    expect(thread.messages).toHaveLength(2);
    call("POST", `wholesale-inquiries/${made.id}/close`);
    expect(
      code(() =>
        call("POST", `wholesale-inquiries/${made.id}/messages`, {
          body: "more",
        }),
      ),
    ).toBe("409 inquiry_closed");
  });
});

describe("wholesale looks", () => {
  it("prices a look for buyers and takes the price back", () => {
    const read = () =>
      (
        call("GET", "me/wholesale")!.body as {
          looks: { post_id: string; price_minor: number | null }[];
        }
      ).looks.find((l) => l.post_id === "look-1")!;
    expect(read().price_minor).toBeNull();
    call("PUT", "me/wholesale/looks/look-1", {
      price_minor: 48_000,
      currency: "NGN",
      min_units: 6,
    });
    expect(read().price_minor).toBe(48_000);
    expect(
      code(() =>
        call("PUT", "me/wholesale/looks/look-1", {
          price_minor: 0,
          currency: "NGN",
          min_units: 1,
        }),
      ),
    ).toBe("422 validation_failed");
    call("DELETE", "me/wholesale/looks/look-1");
    expect(read().price_minor).toBeNull();
  });
});

describe("press kit images and replays", () => {
  it("adds and removes a kit picture for its owner only", () => {
    const kit = call("GET", `designers/${actor}/press-kit`)!.body as {
      id: string;
    };
    const image = call("POST", `press-kits/${kit.id}/images`, {
      media_id: "m1",
      caption: "Look 1",
    })!.body as { id: string };
    expect(
      (
        call("GET", `designers/${actor}/press-kit`)!.body as {
          images: unknown[];
        }
      ).images,
    ).toHaveLength(1);
    expect(
      code(() =>
        call("POST", `press-kits/${kit.id}/images`, {}, "someone.else"),
      ),
    ).toBe("404 not_found");
    call("DELETE", `press-kits/${kit.id}/images/${image.id}`);
    expect(
      (
        call("GET", `designers/${actor}/press-kit`)!.body as {
          images: unknown[];
        }
      ).images,
    ).toHaveLength(0);
  });

  it("keeps an event's press kit editable by its host and hidden until shown", () => {
    const kit = call("GET", "events/e1/press-kit")!.body as {
      id: string;
      can_edit: boolean;
    };
    expect(kit.can_edit).toBe(true);
    call("PUT", "events/e1/press-kit", { bio: "Lagos show", published: false });
    expect(code(() => call("GET", "events/e1/press-kit", {}, "reader"))).toBe(
      "404 not_found",
    );
    expect(
      code(() => call("PUT", "events/e1/press-kit", { bio: "x" }, "reader")),
    ).toBe("403 forbidden");
    call("PUT", "events/e1/press-kit", { bio: "Lagos show", published: true });
    const seen = call("GET", "events/e1/press-kit", {}, "reader")!.body as {
      bio: string;
      can_edit: boolean;
    };
    expect(seen).toMatchObject({ bio: "Lagos show", can_edit: false });
    const image = call("POST", `press-kits/${kit.id}/images`, {
      media_id: "m1",
    })!.body as { id: string };
    expect(image.id).toBeTruthy();
  });

  it("holds replays back from unverified press", () => {
    call("PUT", "me/press-profile", { outlet: "Vogue Africa" });
    expect(code(() => call("GET", "press/replays"))).toBe("403 forbidden");
  });
});
