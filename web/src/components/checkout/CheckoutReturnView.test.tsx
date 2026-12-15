import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { CheckoutReturnView } from "./CheckoutReturnView";

describe("CheckoutReturnView", () => {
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
