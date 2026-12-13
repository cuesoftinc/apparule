// The mock API of wholesale orders and samples behaves like the real one.
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { resetModelsStore } from "./models-store";
import { resetTradeStore, type TradeStore } from "./trade-store";

let store: TradeStore;
const staff = "kiki.adeyemi";
const designer = "amara.designs";
const buyer = "tunde.o";
const other = "maisonbisi";
const call = (
  method: string,
  path: string,
  body: Record<string, unknown> = {},
  as = buyer,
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

type Order = {
  id: string;
  state: string;
  as: string;
  total_units: number;
  total_minor: number;
  lead_time_days: number | null;
  decision_note: string;
  lines: {
    id: string;
    size_label: string;
    quantity: number;
    unit_price_minor: number;
    accepted_unit_price_minor: number | null;
  }[];
};

beforeEach(() => {
  resetModelsStore();
  store = resetTradeStore();
  call(
    "PUT",
    "me/wholesale",
    {
      enabled: true,
      min_order_units: 8,
      min_order_minor: 400_000,
      currency: "USD",
    },
    designer,
  );
  call(
    "PUT",
    "me/buyer-profile",
    { store_name: "Lagos Concept", store_type: "boutique" },
    buyer,
  );
});

function verifyBuyer() {
  call(
    "POST",
    "me/buyer-profile/verification",
    { note: "company page" },
    buyer,
  );
  call(
    "POST",
    `staff/verifications/buyer/${buyer}`,
    { decision: "approve" },
    staff,
  );
}
const place = (lines: Record<string, unknown>[], as = buyer) =>
  call(
    "POST",
    `designers/${designer}/wholesale-orders`,
    { note: "For spring", lines },
    as,
  );

describe("placing an order", () => {
  it("is for verified buyers only", () => {
    expect(
      code(() => place([{ post_id: "look-1", size_label: "M", quantity: 8 }])),
    ).toBe("403 forbidden");
    expect(
      reason(() =>
        place([{ post_id: "look-1", size_label: "M", quantity: 8 }]),
      ),
    ).toEqual({ reason: "buyer_unverified" });
    expect(
      reason(() =>
        place([{ post_id: "look-1", size_label: "M", quantity: 8 }], other),
      ),
    ).toEqual({ reason: "buyer_required" });
  });

  it("prices from the designer's offer, merges a repeated size and totals the order", () => {
    verifyBuyer();
    const order = place([
      { post_id: "look-1", size_label: "M", quantity: 4, unit_price_minor: 1 },
      { post_id: "look-1", size_label: "M", quantity: 2 },
      { post_id: "look-1", size_label: "L", quantity: 4 },
    ]).body as Order;
    expect(order.state).toBe("requested");
    expect(order.as).toBe("buyer");
    expect(order.lines).toHaveLength(2);
    expect(order.lines[0]).toMatchObject({
      size_label: "M",
      quantity: 6,
      unit_price_minor: 48_000,
    });
    expect(order.total_units).toBe(10);
    expect(order.total_minor).toBe(480_000);
  });

  it("refuses a look below its minimum with the numbers", () => {
    verifyBuyer();
    const fn = () =>
      place([{ post_id: "look-1", size_label: "M", quantity: 5 }]);
    expect(code(fn)).toBe("422 below_minimum");
    expect(reason(fn)).toEqual({
      reason: "below_minimum",
      post_id: "look-1",
      min_units: 6,
    });
  });

  it("refuses an order below the order minimums with the numbers", () => {
    verifyBuyer();
    call(
      "PUT",
      "me/wholesale",
      {
        enabled: true,
        min_order_units: 12,
        min_order_minor: 900_000,
        currency: "USD",
      },
      designer,
    );
    const fn = () =>
      place([{ post_id: "look-1", size_label: "M", quantity: 10 }]);
    expect(reason(fn)).toMatchObject({
      reason: "below_minimum",
      min_order_units: 12,
      min_order_minor: 900_000,
      total_units: 10,
      total_minor: 480_000,
    });
  });

  it("refuses a look the designer does not offer, and more than 40 lines", () => {
    verifyBuyer();
    expect(
      code(() => place([{ post_id: "nope", size_label: "M", quantity: 8 }])),
    ).toBe("422 validation_failed");
    const many = Array.from({ length: 41 }, (_, i) => ({
      post_id: "look-1",
      size_label: `S${i}`,
      quantity: 1,
    }));
    expect(code(() => place(many))).toBe("422 validation_failed");
  });
});

describe("answering an order", () => {
  function requested() {
    verifyBuyer();
    return place([{ post_id: "look-1", size_label: "M", quantity: 10 }])
      .body as Order;
  }
  const act = (
    id: string,
    action: string,
    body: Record<string, unknown> = {},
    as = designer,
  ) => call("POST", `wholesale-orders/${id}/${action}`, body, as).body as Order;

  it("shows each side its own view and keeps outsiders out", () => {
    const order = requested();
    expect(
      (call("GET", `wholesale-orders/${order.id}`, {}, designer).body as Order)
        .as,
    ).toBe("designer");
    expect(
      code(() => call("GET", `wholesale-orders/${order.id}`, {}, other)),
    ).toBe("404 not_found");
    const mine = (as: string, query = "") =>
      (
        call("GET", "me/wholesale-orders", {}, as, query).body as {
          items: Order[];
        }
      ).items;
    expect(mine(buyer)).toHaveLength(1);
    expect(mine(designer, "as=buyer")).toHaveLength(0);
    expect(mine(designer, "as=designer&state=requested")).toHaveLength(1);
    expect(mine(designer, "state=accepted")).toHaveLength(0);
  });

  it("accepts with adjusted unit prices and a lead time, then fulfils", () => {
    const order = requested();
    const accepted = act(order.id, "accept", {
      note: "Ready in four weeks",
      lead_time_days: 28,
      lines: [{ line_id: order.lines[0].id, unit_price_minor: 45_000 }],
    });
    expect(accepted).toMatchObject({
      state: "accepted",
      lead_time_days: 28,
      decision_note: "Ready in four weeks",
      total_minor: 450_000,
    });
    expect(accepted.lines[0].accepted_unit_price_minor).toBe(45_000);
    expect(code(() => act(order.id, "cancel", {}, buyer))).toBe(
      "409 order_state",
    );
    expect(act(order.id, "fulfill").state).toBe("fulfilled");
    expect(code(() => act(order.id, "fulfill"))).toBe("409 order_state");
  });

  it("declines only with a reason", () => {
    const order = requested();
    expect(code(() => act(order.id, "decline", { note: " " }))).toBe(
      "422 validation_failed",
    );
    expect(act(order.id, "decline", { note: "Out of stock" })).toMatchObject({
      state: "declined",
      decision_note: "Out of stock",
    });
  });

  it("lets the buyer cancel before acceptance, and only the buyer", () => {
    const order = requested();
    expect(reason(() => act(order.id, "cancel", {}, designer))).toEqual({
      reason: "buyer_only",
    });
    expect(reason(() => act(order.id, "accept", {}, buyer))).toEqual({
      reason: "designer_only",
    });
    expect(act(order.id, "cancel", {}, buyer).state).toBe("cancelled");
  });
});

describe("samples", () => {
  const ask = (as = buyer, size = "M") =>
    call(
      "POST",
      `designers/${designer}/sample-requests`,
      { post_id: "look-1", size_label: size, note: "For the shoot" },
      as,
    ).body as { id: string; state: string };
  const act = (
    id: string,
    action: string,
    body: Record<string, unknown> = {},
    as = designer,
  ) =>
    call("POST", `sample-requests/${id}/${action}`, body, as).body as {
      state: string;
      decision_note: string;
      as: string;
    };

  it("asks once per look while one is open, for verified buyers", () => {
    expect(code(() => ask())).toBe("403 forbidden");
    verifyBuyer();
    expect(ask().state).toBe("requested");
    expect(code(() => ask())).toBe("409 sample_open");
    expect(
      code(() =>
        call("POST", `designers/${designer}/sample-requests`, {
          post_id: "nope",
          size_label: "M",
        }),
      ),
    ).toBe("422 validation_failed");
  });

  it("is approved, then shipped with a note", () => {
    verifyBuyer();
    const sample = ask();
    expect(code(() => act(sample.id, "ship"))).toBe("409 sample_state");
    expect(act(sample.id, "approve", { note: "Yes" }).state).toBe("approved");
    expect(act(sample.id, "ship", { note: "Tracking 123" })).toMatchObject({
      state: "shipped",
      decision_note: "Tracking 123",
    });
    expect(ask().state).toBe("requested");
  });

  it("is declined only with a reason, and only by the designer", () => {
    verifyBuyer();
    const sample = ask();
    expect(
      reason(() => act(sample.id, "decline", { note: "x" }, buyer)),
    ).toEqual({ reason: "designer_only" });
    expect(code(() => act(sample.id, "decline", { note: "" }))).toBe(
      "422 validation_failed",
    );
    expect(act(sample.id, "decline", { note: "Not in stock" })).toMatchObject({
      state: "declined",
      decision_note: "Not in stock",
    });
    const listed = (
      call("GET", "me/sample-requests", {}, designer, "as=designer").body as {
        items: { as: string }[];
      }
    ).items;
    expect(listed[0].as).toBe("designer");
  });
});

describe("line sheet", () => {
  it("is a CSV for a verified buyer or the designer", () => {
    expect(
      code(() => call("GET", `designers/${designer}/wholesale/line-sheet.csv`)),
    ).toBe("403 forbidden");
    verifyBuyer();
    const reply = call("GET", `designers/${designer}/wholesale/line-sheet.csv`);
    expect(reply.csv?.split("\n")[0]).toBe(
      "Look,Caption,Wholesale Price,Currency,Minimum Units",
    );
    expect(reply.csv).toContain("look-1,Ankara Wrap Dress,480,USD,6");
    expect(
      call(
        "GET",
        `designers/${designer}/wholesale/line-sheet.csv`,
        {},
        designer,
      ).csv,
    ).toBeDefined();
  });
});
