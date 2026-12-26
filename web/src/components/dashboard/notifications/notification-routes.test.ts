import { describe, expect, it } from "vitest";
import type { Notification, NotificationKind } from "@/models";
import { fixtureNotification } from "@/components/ui/fixtures";
import { PARENT_CONSENT_NOTICES } from "@/models/entities/notification";
import { SUPPORT_HREF } from "../settings/settings-nav";
import { postOf, routeOf } from "./notification-routes";

const of = (kind: NotificationKind, payload_ref = "ref-1"): Notification => ({
  ...fixtureNotification,
  kind,
  payload_ref,
  actor: { username: "amara.designs", avatar_url: null },
});

describe("notification routes (the mobile notificationRoute)", () => {
  it("likes and comments open the post", () => {
    expect(postOf(of("like", "post-1"))).toBe("post-1");
    expect(postOf(of("comment", "post-2"))).toBe("post-2");
  });

  it("order rows open the order, payouts the earnings, follows the profile", () => {
    expect(postOf(of("quote"))).toBeNull();
    expect(routeOf(of("quote", "req-1"))).toBe("/dashboard/orders/req-1");
    expect(routeOf(of("status_change", "req-2"))).toBe(
      "/dashboard/orders/req-2",
    );
    expect(routeOf(of("payout", "req-3"))).toBe("/dashboard/earnings");
    expect(routeOf(of("payout_ready", "acc-1"))).toBe(
      "/dashboard/settings/payout",
    );
    expect(postOf(of("payout_ready", "acc-1"))).toBeNull();
    expect(routeOf(of("follow"))).toBe("/dashboard/amara.designs");
  });
});

describe("parent approval notices", () => {
  it("open Parent Approval, never a post", () => {
    for (const kind of PARENT_CONSENT_NOTICES) {
      expect(postOf(of(kind, "tobi.makes"))).toBeNull();
      expect(routeOf(of(kind, "tobi.makes"))).toBe(
        "/dashboard/settings/parent-approval",
      );
    }
    expect(PARENT_CONSENT_NOTICES).toHaveLength(3);
  });
});

describe("report decisions", () => {
  it("open the support page, never a post", () => {
    const decision = of("report_update", "rep-1");
    expect(postOf(decision)).toBeNull();
    expect(routeOf(decision)).toBe(SUPPORT_HREF);
  });
});

describe("wholesale order and sample notices (R122)", () => {
  const notice = (kind: Notification["kind"]) =>
    ({ kind, payload_ref: "ord 1", actor: null }) as unknown as Notification;
  it("open the order or the sample request, and no post", () => {
    for (const kind of [
      "wholesale_order",
      "wholesale_order_decision",
    ] as const) {
      expect(postOf(notice(kind))).toBeNull();
      expect(routeOf(notice(kind))).toBe("/dashboard/wholesale/orders/ord%201");
    }
    for (const kind of ["sample_request", "sample_decision"] as const) {
      expect(postOf(notice(kind))).toBeNull();
      expect(routeOf(notice(kind))).toBe(
        "/dashboard/wholesale/samples/ord%201",
      );
    }
  });
});

describe("a ready try-on notice", () => {
  it("opens the post it names", () => {
    const n = of("try_on_ready", "post-1");
    expect(postOf(n)).toBeNull();
    expect(routeOf(n)).toBe("/p/post-1");
  });
});
