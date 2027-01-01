import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { PaystackFeeNote } from "./PaystackFeeNote";

describe("PaystackFeeNote", () => {
  it("shows the rule for a Paystack currency only", () => {
    const { rerender } = render(<PaystackFeeNote currency="NGN" />);
    expect(
      screen.getByText(
        "Paystack's processing fee is added at checkout and isn't refundable.",
      ),
    ).toBeTruthy();
    rerender(<PaystackFeeNote currency="EUR" />);
    expect(screen.queryByTestId("paystack-fee-note")).toBeNull();
  });

  it("does not say the fee is kept while a refund gives it back", () => {
    render(<PaystackFeeNote currency="NGN" feeRefunded />);
    expect(screen.getByTestId("paystack-fee-note").textContent).toBe(
      "Paystack's processing fee is added at checkout.",
    );
  });
});
