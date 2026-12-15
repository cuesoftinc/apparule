// @vitest-environment node
// The mock answers the compose/upload journey with the keys the real API sends (issue 430, N143). The contract is the Go structs in
// api/common/internal/model: a field with no `omitempty` is always on the wire, one with it only when set. This reads those structs and
// fails when a mock answer misses a field the API always sends, or carries one the API never does, so the mock cannot drift from the
// API unnoticed. (The compose journey compares the same answers with the live stack; this one needs no stack.)
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { beforeEach, describe, expect, it } from "vitest";
import { resetStore } from "./store";
import type { MockStore } from "./store";

const MODEL = resolve(__dirname, "../../../api/common/internal/model/model.go");

interface Fields {
  always: string[];
  sometimes: string[];
}

/** The JSON keys of one Go struct, split by whether `omitempty` is on them. */
function goFields(name: string): Fields {
  const src = readFileSync(MODEL, "utf8");
  const start = src.indexOf(`type ${name} struct {`);
  if (start < 0) throw new Error(`struct ${name} not found in model.go`);
  const body = src.slice(start, src.indexOf("\n}", start));
  const out: Fields = { always: [], sometimes: [] };
  for (const m of body.matchAll(/`json:"([a-z_0-9]+)(,omitempty)?"`/g))
    (m[2] ? out.sometimes : out.always).push(m[1]);
  if (!out.always.length) throw new Error(`struct ${name} has no JSON fields`);
  return out;
}

/** Every key the API always sends is on the answer, and the answer has no key the API does not know. */
function expectContract(answer: unknown, struct: string, where: string) {
  const { always, sometimes } = goFields(struct);
  const keys = Object.keys(answer as object);
  expect(
    always.filter((k) => !keys.includes(k)),
    `${where}: fields the API always sends and the mock leaves out`,
  ).toEqual([]);
  expect(
    keys.filter((k) => ![...always, ...sometimes].includes(k)),
    `${where}: fields the mock sends and the API does not`,
  ).toEqual([]);
}

const delivery = {
  recipient_name: "Kiki Adeyemi",
  phone: "+2348012345678",
  line1: "14 Adeola Odeku St",
  city: "Lagos",
  state: "Lagos",
  country: "NG",
};

let store: MockStore;
beforeEach(() => {
  store = resetStore();
});

describe("mock answers carry the API's fields (compose journey)", () => {
  it("post create", () => {
    const post = store.createPost("amara.designs", {
      caption: "Look",
      style_tags: ["ankara"],
      base_price_cents: 25_000,
      currency: "USD",
      turnaround_days: 14,
      media: [{ url: "/demo/outfit-w00.jpg", alt_text: "Look" }],
    });
    expectContract(post, "Post", "post create");
    expect(post.model_tags).toEqual([]);
  });

  it("request, quote, pay and the order read", () => {
    const created = store.createRequest("kiki.adeyemi", "post-asooke-set", {
      session_id: "sess-recent-scan",
      delivery,
    });
    expectContract(created, "Order", "request");
    const quoted = store.quote(
      created.id,
      "maisonbisi",
      4_500_000,
      "2027-01-30",
    );
    expectContract(quoted, "Order", "quote");
    const paid = store.pay(created.id, "kiki.adeyemi");
    const { checkout, ...order } = paid;
    expectContract(order, "Order", "pay");
    expectContract(checkout, "Checkout", "pay checkout");
    expectContract(order.payment, "Payment", "pay payment");
    const read = store.order(created.id, "kiki.adeyemi");
    expectContract(read, "Order", "order read");
    expectContract(read.payment, "Payment", "order read payment");
    // The one-order read carries `review` only once one is left.
    expect("review" in read).toBe(false);
  });

  it("every seeded order and payment", () => {
    for (const o of store.orders) {
      expectContract(
        Object.fromEntries(Object.entries(o).filter(([k]) => k !== "review")),
        "Order",
        o.id,
      );
      if (o.payment) expectContract(o.payment, "Payment", `${o.id} payment`);
    }
  });
});
