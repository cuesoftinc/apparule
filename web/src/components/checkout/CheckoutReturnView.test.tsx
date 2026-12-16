import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const release = vi.hoisted(() => vi.fn());
vi.mock("@/models/repositories/orders-repo", () => ({
  releaseCancelledCheckout: release,
}));
import { CheckoutReturnView } from "./CheckoutReturnView";

describe("CheckoutReturnView", () => {
  beforeEach(() => {
    release.mockClear();
    window.history.pushState({}, "", "/");
  });

  it("frees an order the customer walked away from, once, by its reference", () => {
    window.history.pushState({}, "", "/orders/cancelled?ref=apr_abc_1");
    render(<CheckoutReturnView kind="orders" outcome="cancelled" />);
    expect(release).toHaveBeenCalledTimes(1);
    expect(release).toHaveBeenCalledWith("apr_abc_1");
  });

  it("frees nothing on a paid return, an ad return or a return without a reference", () => {
    window.history.pushState({}, "", "/orders/paid?ref=apr_abc_1");
    render(<CheckoutReturnView kind="orders" outcome="paid" />);
    window.history.pushState({}, "", "/ads/cancelled?ref=adc_abc_1");
    render(<CheckoutReturnView kind="ads" outcome="cancelled" />);
    window.history.pushState({}, "", "/orders/cancelled");
    render(<CheckoutReturnView kind="orders" outcome="cancelled" />);
    expect(release).not.toHaveBeenCalled();
  });

  it.each([
    ["ads", "paid", "Payment received", "/dashboard/ads"],
    ["ads", "cancelled", "Payment cancelled", "/dashboard/ads"],
    ["orders", "paid", "Payment received", "/dashboard/orders"],
    ["orders", "cancelled", "Payment cancelled", "/dashboard/orders"],
  ] as const)("%s %s", (kind, outcome, title, href) => {
    render(<CheckoutReturnView kind={kind} outcome={outcome} />);
    expect(screen.getByRole("heading", { name: title })).toBeTruthy();
    expect(screen.getByRole("link").getAttribute("href")).toBe(href);
  });
});
