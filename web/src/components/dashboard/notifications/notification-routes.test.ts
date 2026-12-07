import { describe, expect, it } from "vitest";
import type { Notification, NotificationKind } from "@/models";
import { fixtureNotification } from "@/components/ui/fixtures";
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
    expect(routeOf(of("follow"))).toBe("/dashboard/amara.designs");
  });
});
