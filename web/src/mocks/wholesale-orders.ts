// TEST_MODE twin of the wholesale order, sample and line sheet routes (R122).
// Prices come from the designer's offer, never from the request; no payment.
import type {
  OrderLine,
  SampleRequest,
  WholesaleOrder,
} from "@/models/entities/trade";
import { MockApiError } from "./http";
import { personRef } from "./accounts-trade";
import type { TradeReply, TradeStore } from "./trade-store";

export type MockOrder = WholesaleOrder & {
  buyer_username: string;
  designer_username: string;
};
export type MockSample = SampleRequest & {
  buyer_username: string;
  designer_username: string;
};

const NOW = () => new Date().toISOString();
const ok = (body: unknown, status = 200): TradeReply => ({ status, body });
const fail = (code: string, message: string, status: number, reason?: string) =>
  new MockApiError(code, message, status, reason ? { reason } : undefined);

interface Offer {
  caption: string;
  price_minor: number;
  currency: string;
  min_units: number;
}

/** The look a designer offers wholesale: one they priced, or the seeded first look. */
function offerOf(
  store: TradeStore,
  designer: string,
  postId: string,
): Offer | null {
  const priced = store.lookPrices.get(`${designer}:${postId}`);
  const terms = store.terms.get(designer);
  if (priced) {
    return {
      caption: postId === "look-2" ? "Aso Oke Set" : "Ankara Wrap Dress",
      price_minor: priced.price_minor,
      currency: priced.currency,
      min_units: priced.min_units,
    };
  }
  if (postId === "look-1" && terms?.enabled && terms.currency) {
    return {
      caption: "Ankara Wrap Dress",
      price_minor: 48_000,
      currency: terms.currency,
      min_units: 6,
    };
  }
  return null;
}

function needVerifiedBuyer(store: TradeStore, actor: string) {
  store.need(actor, "buyer");
  if (store.buyers.get(actor)?.verification.status !== "verified") {
    throw fail(
      "forbidden",
      "Staff must verify your buyer account first",
      403,
      "buyer_unverified",
    );
  }
}

function openDesigner(store: TradeStore, designer: string) {
  if (!store.terms.get(designer)?.enabled) {
    throw new MockApiError("not_found", "Not found", 404);
  }
}

function paged<T extends { as: string; state: string }>(
  rows: T[],
  query: URLSearchParams,
) {
  const as = query.get("as");
  const state = query.get("state");
  return ok({
    items: rows.filter(
      (r) => (!as || r.as === as) && (!state || r.state === state),
    ),
    next_cursor: null,
  });
}

const seen = <T extends { buyer_username: string; designer_username: string }>(
  row: T,
  actor: string,
): T & { as: "buyer" | "designer" } => ({
  ...row,
  as: row.designer_username === actor ? "designer" : "buyer",
});

function totals(order: MockOrder) {
  order.total_units = order.lines.reduce((n, l) => n + l.quantity, 0);
  order.total_minor = order.lines.reduce(
    (n, l) =>
      n + l.quantity * (l.accepted_unit_price_minor ?? l.unit_price_minor),
    0,
  );
}

export function routeWholesale(
  store: TradeStore,
  method: string,
  path: string,
  actor: string,
  body: Record<string, unknown>,
  query: URLSearchParams,
): TradeReply | null {
  const m = (re: RegExp) => path.match(re);
  let r: RegExpMatchArray | null;

  if ((r = m(/^designers\/([^/]+)\/wholesale-orders$/)) && method === "POST") {
    needVerifiedBuyer(store, actor);
    openDesigner(store, r[1]);
    const input = Array.isArray(body.lines)
      ? (body.lines as Record<string, unknown>[])
      : [];
    if (input.length === 0 || input.length > 40) {
      throw new MockApiError("validation_failed", "Add 1 to 40 lines", 422);
    }
    const merged = new Map<string, OrderLine>();
    let currency = "";
    for (const row of input) {
      const postId = String(row.post_id ?? "");
      const size = String(row.size_label ?? "").trim();
      const quantity = Number(row.quantity);
      const offer = offerOf(store, r[1], postId);
      if (!offer || !size || !(quantity >= 1)) {
        throw new MockApiError(
          "validation_failed",
          "Check the order lines",
          422,
        );
      }
      if (currency && currency !== offer.currency) {
        throw new MockApiError(
          "validation_failed",
          "One currency per order",
          422,
        );
      }
      currency = offer.currency;
      const key = `${postId}:${size}`;
      const line = merged.get(key);
      if (line) line.quantity += quantity;
      else {
        merged.set(key, {
          id: `line-${merged.size + 1}-${store.orders.length + 1}`,
          post_id: postId,
          caption: offer.caption,
          image_url: null,
          size_label: size,
          quantity,
          unit_price_minor: offer.price_minor,
          accepted_unit_price_minor: null,
        });
      }
    }
    const lines = [...merged.values()];
    for (const postId of new Set(lines.map((l) => l.post_id))) {
      const units = lines
        .filter((l) => l.post_id === postId)
        .reduce((n, l) => n + l.quantity, 0);
      const min = offerOf(store, r[1], postId)!.min_units;
      if (units < min) {
        throw new MockApiError(
          "below_minimum",
          "This look is below its minimum",
          422,
          { reason: "below_minimum", post_id: postId, min_units: min },
        );
      }
    }
    const terms = store.terms.get(r[1])!;
    const units = lines.reduce((n, l) => n + l.quantity, 0);
    const value = lines.reduce(
      (n, l) => n + l.quantity * l.unit_price_minor,
      0,
    );
    if (
      units < terms.min_order_units ||
      (terms.min_order_minor !== null && value < terms.min_order_minor)
    ) {
      throw new MockApiError(
        "below_minimum",
        "The order is below the minimum",
        422,
        {
          reason: "below_minimum",
          min_order_units: terms.min_order_units,
          min_order_minor: terms.min_order_minor,
          total_units: units,
          total_minor: value,
        },
      );
    }
    const buyer = store.buyers.get(actor)!;
    const order: MockOrder = {
      id: `ord-${store.orders.length + 1}`,
      state: "requested",
      as: "buyer",
      buyer: personRef(store, actor),
      store_name: buyer.store_name,
      designer: personRef(store, r[1]),
      inquiry_id: (body.inquiry_id as string) ?? null,
      currency,
      note: String(body.note ?? ""),
      decision_note: "",
      lead_time_days: null,
      total_units: units,
      total_minor: value,
      lines,
      created_at: NOW(),
      decided_at: null,
      fulfilled_at: null,
      cancelled_at: null,
      buyer_username: actor,
      designer_username: r[1],
    };
    store.orders.push(order);
    return ok(seen(order, actor), 201);
  }

  if (path === "me/wholesale-orders" && method === "GET") {
    return paged(
      store.orders
        .filter(
          (o) => o.buyer_username === actor || o.designer_username === actor,
        )
        .map((o) => seen(o, actor)),
      query,
    );
  }

  if ((r = m(/^wholesale-orders\/([^/]+)$/)) && method === "GET") {
    return ok(seen(partyOrder(store, r[1], actor), actor));
  }

  if (
    (r = m(/^wholesale-orders\/([^/]+)\/(accept|decline|cancel|fulfill)$/)) &&
    method === "POST"
  ) {
    const order = partyOrder(store, r[1], actor);
    const designer = order.designer_username === actor;
    const action = r[2];
    if ((action === "cancel") === designer) {
      throw fail(
        "forbidden",
        action === "cancel" ? "Buyers only" : "Designers only",
        403,
        action === "cancel" ? "buyer_only" : "designer_only",
      );
    }
    const from = action === "fulfill" ? "accepted" : "requested";
    if (order.state !== from) {
      throw new MockApiError("order_state", "The order has moved on", 409);
    }
    const note = String(body.note ?? "").trim();
    if (action === "decline" && !note) {
      throw new MockApiError("validation_failed", "Say why", 422);
    }
    if (action === "accept") {
      order.decision_note = note;
      order.lead_time_days =
        body.lead_time_days === undefined ? null : Number(body.lead_time_days);
      for (const row of (body.lines as {
        line_id: string;
        unit_price_minor: number;
      }[]) ?? []) {
        const line = order.lines.find((l) => l.id === row.line_id);
        if (line) line.accepted_unit_price_minor = Number(row.unit_price_minor);
      }
      order.state = "accepted";
      order.decided_at = NOW();
      totals(order);
    } else if (action === "decline") {
      order.state = "declined";
      order.decision_note = note;
      order.decided_at = NOW();
    } else if (action === "cancel") {
      order.state = "cancelled";
      order.cancelled_at = NOW();
    } else {
      order.state = "fulfilled";
      order.fulfilled_at = NOW();
    }
    return ok(seen(order, actor));
  }

  if ((r = m(/^designers\/([^/]+)\/sample-requests$/)) && method === "POST") {
    needVerifiedBuyer(store, actor);
    openDesigner(store, r[1]);
    const postId = String(body.post_id ?? "");
    const size = String(body.size_label ?? "").trim();
    const offer = offerOf(store, r[1], postId);
    if (!offer || !size) {
      throw new MockApiError(
        "validation_failed",
        "Choose a wholesale look and a size",
        422,
      );
    }
    if (
      store.samples.some(
        (s) =>
          s.buyer_username === actor &&
          s.post_id === postId &&
          (s.state === "requested" || s.state === "approved"),
      )
    ) {
      throw new MockApiError("sample_open", "A sample is already open", 409);
    }
    const sample: MockSample = {
      id: `smp-${store.samples.length + 1}`,
      state: "requested",
      as: "buyer",
      buyer: personRef(store, actor),
      store_name: store.buyers.get(actor)!.store_name,
      designer: personRef(store, r[1]),
      post_id: postId,
      caption: offer.caption,
      image_url: null,
      size_label: size,
      note: String(body.note ?? ""),
      decision_note: "",
      created_at: NOW(),
      decided_at: null,
      shipped_at: null,
      buyer_username: actor,
      designer_username: r[1],
    };
    store.samples.push(sample);
    return ok(seen(sample, actor), 201);
  }

  if (path === "me/sample-requests" && method === "GET") {
    return paged(
      store.samples
        .filter(
          (s) => s.buyer_username === actor || s.designer_username === actor,
        )
        .map((s) => seen(s, actor)),
      query,
    );
  }

  if (
    (r = m(/^sample-requests\/([^/]+)\/(approve|decline|ship)$/)) &&
    method === "POST"
  ) {
    const sample = store.samples.find((s) => s.id === r![1]);
    if (
      !sample ||
      (sample.buyer_username !== actor && sample.designer_username !== actor)
    ) {
      throw new MockApiError("not_found", "Not found", 404);
    }
    if (sample.designer_username !== actor) {
      throw fail("forbidden", "Designers only", 403, "designer_only");
    }
    const action = r[2];
    if (sample.state !== (action === "ship" ? "approved" : "requested")) {
      throw new MockApiError("sample_state", "The request has moved on", 409);
    }
    const note = String(body.note ?? "").trim();
    if (action === "decline" && !note) {
      throw new MockApiError("validation_failed", "Say why", 422);
    }
    sample.decision_note = note;
    sample.state =
      action === "approve"
        ? "approved"
        : action === "decline"
          ? "declined"
          : "shipped";
    if (action === "ship") sample.shipped_at = NOW();
    else sample.decided_at = NOW();
    return ok(seen(sample, actor));
  }

  if (
    (r = m(/^designers\/([^/]+)\/wholesale\/line-sheet\.csv$/)) &&
    method === "GET"
  ) {
    if (r[1] !== actor) needVerifiedBuyer(store, actor);
    openDesigner(store, r[1]);
    const first = offerOf(store, r[1], "look-1");
    const rows = [
      "Look,Caption,Wholesale Price,Currency,Minimum Units",
      ...(first
        ? [
            `look-1,${first.caption},${first.price_minor / 100},${first.currency},${first.min_units}`,
          ]
        : []),
    ];
    return { status: 200, body: null, csv: `${rows.join("\n")}\n` };
  }
  return null;
}

function partyOrder(store: TradeStore, id: string, actor: string): MockOrder {
  const order = store.orders.find((o) => o.id === id);
  if (
    !order ||
    (order.buyer_username !== actor && order.designer_username !== actor)
  ) {
    throw new MockApiError("not_found", "Not found", 404);
  }
  return order;
}
