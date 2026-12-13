import { describe, expect, it } from "vitest";
import { ORDER_STATUSES } from "@/models";
import { fixtureOrder } from "@/components/ui/fixtures";
import {
  FILTERS,
  actionsFor,
  bannerFor,
  canOpenDispute,
  dueLine,
  matchesFilter,
  settlementNote,
} from "./orders-copy";

const orderIn = (status: (typeof ORDER_STATUSES)[number]) => ({
  ...fixtureOrder,
  status,
});

describe("orders copy (Figma Web 06)", () => {
  it("filters split the open orders from the finished ones", () => {
    expect(FILTERS.map((f) => f.label)).toEqual([
      "All",
      "In Progress",
      "Completed",
    ]);
    for (const status of ORDER_STATUSES) {
      expect(matchesFilter(status, "all")).toBe(true);
      expect(matchesFilter(status, "in_progress")).not.toBe(
        matchesFilter(status, "completed"),
      );
    }
    expect(matchesFilter("disputed", "in_progress")).toBe(true);
    expect(matchesFilter("delivered", "completed")).toBe(true);
    expect(matchesFilter("refunded", "completed")).toBe(true);
  });

  it("the shopper is told the payment is held until they receive the order", () => {
    for (const status of ["paid", "in_progress", "shipped"] as const) {
      expect(bannerFor(orderIn(status), "customer").line).toContain(
        "Your payment is held until you receive your order",
      );
    }
    expect(bannerFor(orderIn("disputed"), "customer").line).toContain(
      "stays held",
    );
    expect(bannerFor(orderIn("paid"), "designer").line).toContain("held");
    expect(bannerFor(orderIn("delivered"), "customer").line).toContain(
      "How was your order",
    );
  });

  it("customer actions follow the lifecycle", () => {
    const labels = (status: (typeof ORDER_STATUSES)[number]) =>
      actionsFor(orderIn(status), "customer").map((a) => a.label);
    expect(labels("requested")).toEqual(["Cancel Request", "Message Designer"]);
    expect(labels("quoted")).toEqual([
      "Pay ₦45,000",
      "Decline Quote",
      "Message Designer",
    ]);
    expect(labels("paid")).toEqual(["Message Designer"]);
    expect(labels("shipped")).toEqual(["Confirm Delivery", "Message Designer"]);
    expect(labels("delivered")).toEqual(["Rate This Order"]);
    expect(
      actionsFor({ ...orderIn("delivered"), reviewed: true }, "customer"),
    ).toEqual([]);
    expect(labels("disputed")).toEqual(["Message Support"]);
    expect(labels("refunded")).toEqual([]);
    expect(actionsFor(orderIn("quoted"), "customer")[0]?.primary).toBe(true);
  });

  it("designer actions follow the lifecycle", () => {
    const labels = (status: (typeof ORDER_STATUSES)[number]) =>
      actionsFor(orderIn(status), "designer").map((a) => a.label);
    expect(labels("requested")).toEqual([
      "Send Quote",
      "Decline",
      "Message Customer",
    ]);
    expect(labels("paid")).toEqual(["Mark In Progress", "Message Customer"]);
    expect(labels("in_progress")).toEqual(["Mark Shipped", "Message Customer"]);
    expect(labels("cancelled")).toEqual([]);
  });

  it("a dispute opens only while the payout is held", () => {
    expect(ORDER_STATUSES.filter((s) => canOpenDispute(s))).toEqual([
      "paid",
      "in_progress",
      "shipped",
    ]);
  });

  describe("settlementNote", () => {
    const paid = (payment: Record<string, unknown>) => ({
      ...orderIn("shipped"),
      currency: "USD",
      payment: {
        id: "p1",
        request_id: "r1",
        provider: "stripe" as const,
        state: "held" as const,
        currency: "USD",
        amount_cents: 20000,
        platform_fee_cents: 2000,
        ...payment,
      },
    });

    it("says nothing when no refund or card dispute touched the payment", () => {
      expect(settlementNote(orderIn("shipped"), "customer")).toBeNull();
      expect(settlementNote(paid({}), "designer")).toBeNull();
    });

    it("names the amount a partial refund returned, to each side", () => {
      expect(settlementNote(paid({ refunded_cents: 5000 }), "customer")).toBe(
        "$50 of your payment was returned to you.",
      );
      expect(settlementNote(paid({ refunded_cents: 5000 }), "designer")).toBe(
        "$50 of the payment was returned to " +
          fixtureOrder.customer.username +
          ".",
      );
    });

    it("tells both sides a card dispute freezes the payout, then how it ended", () => {
      expect(settlementNote(paid({ chargeback: "open" }), "customer")).toMatch(
        /open dispute.*frozen/,
      );
      expect(settlementNote(paid({ chargeback: "open" }), "designer")).toMatch(
        /opened a dispute.*frozen/,
      );
      expect(settlementNote(paid({ chargeback: "lost" }), "designer")).toMatch(
        /customer’s favour/,
      );
      expect(settlementNote(paid({ chargeback: "won" }), "designer")).toMatch(
        /payment stands/,
      );
    });
  });

  it("dueLine counts the calendar days to the due date", () => {
    const now = new Date(2026, 11, 13, 22, 30);
    expect(dueLine("2026-12-28T00:00:00Z", now)).toEqual({
      title: "Due 28 Dec",
      line: "15 days left",
    });
    expect(dueLine("2026-12-14T00:00:00Z", now).line).toBe("1 day left");
    expect(dueLine("2026-12-13T00:00:00Z", now).line).toBe("Due today");
    expect(dueLine("2026-12-12T00:00:00Z", now).line).toBe("1 day overdue");
    expect(dueLine("2026-12-01T00:00:00Z", now).line).toBe("12 days overdue");
  });
});
