import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { EarningsSummary, TransactionRow } from "./EarningsSummary";
import { fixtureEarnings } from "./fixtures";

describe("EarningsSummary + TransactionRow (§8.2b)", () => {
  it("renders balance (released) and pending (escrow) cards", () => {
    render(<EarningsSummary earnings={fixtureEarnings} />);
    expect(screen.getByTestId("balance-card")).toHaveTextContent("₦55,800");
    expect(screen.getByTestId("pending-card")).toHaveTextContent("₦40,500");
  });

  it("payout rows carry the provider ref; fee lines render negative", () => {
    const payout = fixtureEarnings.transactions[0];
    render(<TransactionRow entry={payout} />);
    expect(screen.getByText(/PSTK-TRF-1058/)).toBeInTheDocument();
    const fee = fixtureEarnings.transactions[1];
    render(<TransactionRow entry={fee} />);
    expect(screen.getByText("−₦6,200")).toBeInTheDocument();
  });

  it("an accepted transfer reads Sent, arriving next working day; one held for an OTP reads Processing", () => {
    const sent = { ...fixtureEarnings.transactions[0], state: "sent" as const };
    const { unmount } = render(<TransactionRow entry={sent} />);
    expect(screen.getByTestId("payout-sent")).toHaveTextContent(
      "Sent, arrives next working day",
    );
    expect(screen.queryByTestId("payout-processing")).toBeNull();
    unmount();
    const held = {
      ...fixtureEarnings.transactions[0],
      state: "pending" as const,
    };
    render(<TransactionRow entry={held} />);
    expect(screen.getByTestId("payout-processing")).toHaveTextContent(
      "Processing",
    );
    expect(screen.queryByTestId("payout-sent")).toBeNull();
    expect(document.querySelector("time")).toBeNull();
  });

  it("a payout whose transfer died reads Payout failed, never Processing", () => {
    const entry = {
      ...fixtureEarnings.transactions[0],
      state: "failed" as const,
    };
    render(<TransactionRow entry={entry} />);
    expect(screen.getByTestId("payout-failed")).toHaveTextContent(
      "Payout failed",
    );
    expect(screen.queryByTestId("payout-processing")).toBeNull();
  });

  it("old payout dates read the UTC calendar day — SSR/client-stable (review P2)", () => {
    // 23:30Z on Jan 15: a host in Lagos (+01:00) would locally render
    // "16 Jan" while a UTC server said "15 Jan" — a hydration mismatch
    // and visible date flip. The ≥30d fallback derives from UTC.
    const entry = {
      ...fixtureEarnings.transactions[0],
      created_at: "2026-01-15T23:30:00Z",
    };
    render(<TransactionRow entry={entry} />);
    const time = screen.getByText("15 Jan");
    expect(time.tagName).toBe("TIME");
    expect(time).toHaveAttribute("dateTime", "2026-01-15T23:30:00Z");
  });

  it("writes US$ and CA$ when two currencies share a symbol on the screen", () => {
    const earnings = { ...fixtureEarnings, currency: "USD" };
    render(<EarningsSummary earnings={earnings} disambiguate />);
    expect(screen.getByTestId("balance-card")).toHaveTextContent("US$55,800");
    const entry = { ...fixtureEarnings.transactions[0], currency: "CAD" };
    render(<TransactionRow entry={entry} disambiguate />);
    expect(screen.getByText("+CA$55,800")).toBeInTheDocument();
  });

  it("a zero-decimal currency keeps its whole amount", () => {
    const earnings = { ...fixtureEarnings, currency: "JPY" };
    render(<EarningsSummary earnings={earnings} />);
    expect(screen.getByTestId("balance-card")).toHaveTextContent("¥5,580,000");
  });
});
