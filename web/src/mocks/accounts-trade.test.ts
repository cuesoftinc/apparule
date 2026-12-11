// The mock API of verified press and buyer accounts behaves like the real one.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { getLiveScale, resetLiveScale } from "./live-scale-store";
import { getLiveStore, resetLiveStore } from "./live-store";
import { resetModelsStore } from "./models-store";
import { resetTradeStore, type TradeStore } from "./trade-store";

let store: TradeStore;
const staff = "kiki.adeyemi";
const press = "amara.designs";
const buyer = "tunde.o";
const call = (
  method: string,
  path: string,
  body: Record<string, unknown> = {},
  as = staff,
  query = "",
) => store.route(method, path, as, body, new URLSearchParams(query))!;
const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return `${e.status} ${e.code}`;
    throw e;
  }
  return "no error";
};

const reason = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return e.details;
  }
  return undefined;
};

beforeEach(() => {
  resetModelsStore();
  resetLiveStore();
  resetLiveScale();
  store = resetTradeStore();
});

function applyPress() {
  call(
    "PUT",
    "me/press-profile",
    {
      outlet: "Vogue Africa",
      outlet_url: "https://vogue.example",
      job_title: "Editor",
      country: "NG",
      bio: "Fashion desk",
    },
    press,
  );
  call(
    "POST",
    "me/press-profile/verification",
    { evidence_url: "https://vogue.example/staff", note: "My staff page" },
    press,
  );
}

describe("staff verification queue", () => {
  it("is for staff only", () => {
    expect(code(() => call("GET", "staff/verifications", {}, press))).toBe(
      "403 forbidden",
    );
    expect(
      code(() =>
        call(
          "POST",
          `staff/verifications/press/${press}`,
          { decision: "approve" },
          press,
        ),
      ),
    ).toBe("403 forbidden");
  });

  it("lists a pending request with the outlet details and the proof", () => {
    applyPress();
    const page = call(
      "GET",
      "staff/verifications",
      {},
      staff,
      "kind=press&state=pending",
    ).body as {
      items: {
        name: string;
        detail: Record<string, string>;
        person: { username: string };
        verification: Record<string, string>;
      }[];
    };
    expect(page.items).toHaveLength(1);
    expect(page.items[0]).toMatchObject({
      name: "Vogue Africa",
      detail: {
        url: "https://vogue.example",
        role: "Editor",
        country: "NG",
        about: "Fashion desk",
        city: "",
      },
      person: { username: press },
      verification: {
        status: "pending",
        evidence_url: "https://vogue.example/staff",
        evidence_note: "My staff page",
      },
    });
  });

  it("keeps press and buyer lists apart and filters by state", () => {
    applyPress();
    call(
      "PUT",
      "me/buyer-profile",
      {
        store_name: "Lagos Concept",
        store_type: "boutique",
        city: "Lagos",
        country: "NG",
        website: "https://lc.example",
      },
      buyer,
    );
    call(
      "POST",
      "me/buyer-profile/verification",
      { note: "Company page" },
      buyer,
    );
    const list = (query: string) =>
      (
        call("GET", "staff/verifications", {}, staff, query).body as {
          items: { name: string }[];
        }
      ).items.map((i) => i.name);
    expect(list("kind=press")).toEqual(["Vogue Africa"]);
    expect(list("kind=buyer&state=pending")).toEqual(["Lagos Concept"]);
    expect(list("kind=buyer&state=verified")).toEqual([]);
  });

  it("approves once, gives the badge and moves the row out of pending", () => {
    applyPress();
    const done = call("POST", `staff/verifications/press/${press}`, {
      decision: "approve",
    }).body as {
      verification: { status: string; badge: boolean };
    };
    expect(done.verification).toMatchObject({
      status: "verified",
      badge: true,
    });
    expect(
      (
        call(
          "GET",
          "staff/verifications",
          {},
          staff,
          "kind=press&state=pending",
        ).body as { items: unknown[] }
      ).items,
    ).toHaveLength(0);
    expect(
      (
        call(
          "GET",
          "staff/verifications",
          {},
          staff,
          "kind=press&state=verified",
        ).body as { items: unknown[] }
      ).items,
    ).toHaveLength(1);
    expect(
      code(() =>
        call("POST", `staff/verifications/press/${press}`, {
          decision: "approve",
        }),
      ),
    ).toBe("409 verification_not_pending");
  });

  it("rejects only with a note and tells the applicant why", () => {
    applyPress();
    expect(
      code(() =>
        call("POST", `staff/verifications/press/${press}`, {
          decision: "reject",
          note: "  ",
        }),
      ),
    ).toBe("422 validation_failed");
    const done = call("POST", `staff/verifications/press/${press}`, {
      decision: "reject",
      note: "Link does not load",
    }).body as {
      verification: { status: string; decision_note: string };
    };
    expect(done.verification).toMatchObject({
      status: "rejected",
      decision_note: "Link does not load",
    });
    const own = call("GET", "me/press-profile", {}, press).body as {
      verification: { status: string; decision_note: string };
    };
    expect(own.verification).toMatchObject({
      status: "rejected",
      decision_note: "Link does not load",
    });
  });

  it("answers 404 for an applicant that has no profile", () => {
    expect(
      code(() =>
        call("POST", "staff/verifications/buyer/nobody", {
          decision: "approve",
        }),
      ),
    ).toBe("404 not_found");
  });
});

describe("public press profile", () => {
  it("opens for any signed-in account, with the badge only after approval", () => {
    applyPress();
    const pending = call("GET", `press/${press}`, {}, buyer).body as {
      outlet: string;
      person: { press_verified: boolean };
      verification: Record<string, unknown>;
    };
    expect(pending.outlet).toBe("Vogue Africa");
    expect(pending.person.press_verified).toBe(false);
    expect(pending.verification.evidence_url).toBeUndefined();
    call("POST", `staff/verifications/press/${press}`, { decision: "approve" });
    const verified = call("GET", `press/${press}`, {}, buyer).body as {
      person: { press_verified: boolean };
      verification: { status: string };
    };
    expect(verified.person.press_verified).toBe(true);
    expect(verified.verification.status).toBe("verified");
  });

  it("keeps the proof for the owner and staff", () => {
    applyPress();
    const own = call("GET", `press/${press}`, {}, press).body as {
      verification: { evidence_url?: string };
    };
    expect(own.verification.evidence_url).toBe("https://vogue.example/staff");
  });

  it("answers 404 for an account that is not press, and leaves early access alone", () => {
    expect(code(() => call("GET", "press/nobody", {}, buyer))).toBe(
      "404 not_found",
    );
    expect(code(() => call("GET", "press/replays", {}, buyer))).toBe(
      "403 press_required",
    );
  });
});

describe("press access to a ticketed live stream", () => {
  const live = "live-ade-aso-oke";
  const access = (as = press) =>
    call("GET", `live/${live}/press-access`, {}, as).body as {
      event_id: string;
      verified: boolean;
      state: string;
      can_request: boolean;
      accreditation_id: string | null;
      pass_code: string | null;
    };

  it("answers press accounts only, and only for a ticketed stream", () => {
    expect(
      code(() => call("GET", `live/${live}/press-access`, {}, buyer)),
    ).toBe("403 press_required");
    applyPress();
    expect(
      code(() => call("GET", "live/live-ade-showcase/press-access", {}, press)),
    ).toBe("404 not_found");
  });

  it("cannot ask until staff verify, then can ask once", () => {
    applyPress();
    expect(access()).toMatchObject({
      verified: false,
      state: "none",
      can_request: false,
    });
    call("POST", `staff/verifications/press/${press}`, { decision: "approve" });
    const open = access();
    expect(open).toMatchObject({
      verified: true,
      state: "none",
      can_request: true,
    });
    call(
      "POST",
      `events/${open.event_id}/accreditations`,
      { note: "Covering" },
      press,
    );
    expect(access()).toMatchObject({ state: "requested", can_request: false });
  });

  it("admits the account to the room only once the host approves", () => {
    applyPress();
    call("POST", `staff/verifications/press/${press}`, { decision: "approve" });
    const { event_id } = access();
    const sent = call(
      "POST",
      `events/${event_id}/accreditations`,
      { note: "x" },
      press,
    ).body as { id: string };
    const stream = getLiveStore().stream(press, live);
    expect(() => getLiveScale().admit(press, stream)).toThrow(/needs a ticket/);
    call("POST", `accreditations/${sent.id}/approve`, {}, staff);
    expect(access()).toMatchObject({
      state: "approved",
      accreditation_id: sent.id,
    });
    expect(access().pass_code).toMatch(/^PRESS-/);
    expect(() => getLiveScale().admit(press, stream)).not.toThrow();
  });

  it("lets a declined account ask again", () => {
    applyPress();
    call("POST", `staff/verifications/press/${press}`, { decision: "approve" });
    const { event_id } = access();
    const sent = call(
      "POST",
      `events/${event_id}/accreditations`,
      { note: "x" },
      press,
    ).body as { id: string };
    call("POST", `accreditations/${sent.id}/decline`, {}, staff);
    expect(access()).toMatchObject({ state: "declined", can_request: true });
  });
});

describe("press kit lookbook and downloads", () => {
  const kitPath = `designers/${staff}/press-kit`;
  function publishedKit() {
    call(
      "PUT",
      "me/press-kit",
      { bio: "Cut to measure", published: true },
      staff,
    );
    const kit = call("GET", kitPath, {}, staff).body as { id: string };
    call(
      "POST",
      `press-kits/${kit.id}/images`,
      { media_id: "m1", caption: "A" },
      staff,
    );
    call(
      "POST",
      `press-kits/${kit.id}/images`,
      { media_id: "m2", caption: "B", kind: "lookbook" },
      staff,
    );
    return kit.id;
  }
  const view = (as: string) =>
    call("GET", kitPath, {}, as).body as {
      images: unknown[];
      lookbook: unknown[];
      downloadable: boolean;
    };

  it("keeps photos and lookbook pages apart", () => {
    publishedKit();
    const kit = view(staff);
    expect(kit.images).toHaveLength(1);
    expect(kit.lookbook).toHaveLength(1);
  });

  it("lets the owner download, and an unverified reader not", () => {
    publishedKit();
    applyPress();
    expect(view(staff).downloadable).toBe(true);
    expect(view(press).downloadable).toBe(false);
    call("POST", `staff/verifications/press/${press}`, { decision: "approve" });
    expect(view(press).downloadable).toBe(true);
  });

  it("answers the downloads with named files only to verified press", () => {
    const id = publishedKit();
    expect(
      code(() => call("GET", `press-kits/${id}/downloads`, {}, buyer)),
    ).toBe("403 press_required");
    applyPress();
    const locked = () => call("GET", `press-kits/${id}/downloads`, {}, press);
    expect(code(locked)).toBe("403 forbidden");
    expect(reason(locked)).toEqual({ reason: "press_unverified" });
    call("POST", `staff/verifications/press/${press}`, { decision: "approve" });
    const bundle = call("GET", `press-kits/${id}/downloads`, {}, press)
      .body as {
      files: { id: string; kind: string; filename: string; url: string }[];
    };
    expect(bundle.files.map((f) => `${f.kind}:${f.filename}`)).toEqual([
      "photo:photo-01.jpg",
      "lookbook:lookbook-01.jpg",
    ]);
    const one = call(
      "GET",
      `press-kits/${id}/downloads/${bundle.files[1].id}`,
      {},
      press,
    ).body as { filename: string; expires_at: string };
    expect(one.filename).toBe("lookbook-01.jpg");
    expect(one.expires_at).toBeTruthy();
  });

  it("stops at 24 photos and 40 lookbook pages", () => {
    const id = publishedKit();
    for (let i = 1; i < 24; i++)
      call("POST", `press-kits/${id}/images`, { media_id: `p${i}` }, staff);
    expect(
      code(() =>
        call("POST", `press-kits/${id}/images`, { media_id: "x" }, staff),
      ),
    ).toBe("409 kit_full");
    for (let i = 1; i < 40; i++)
      call(
        "POST",
        `press-kits/${id}/images`,
        { media_id: `l${i}`, kind: "lookbook" },
        staff,
      );
    expect(
      code(() =>
        call(
          "POST",
          `press-kits/${id}/images`,
          { media_id: "x", kind: "lookbook" },
          staff,
        ),
      ),
    ).toBe("409 kit_full");
  });
});
