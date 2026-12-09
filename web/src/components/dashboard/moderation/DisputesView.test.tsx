// Staff disputes: the list, the three settlements and their guards.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { StaffDispute } from "@/models";
import { ApiError } from "@/lib/api";

const repo = vi.hoisted(() => ({
  disputes: vi.fn(),
  resolveDispute: vi.fn(),
}));
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: repo,
}));
const showToast = vi.fn();
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn() }),
}));

import { DisputesView, split } from "./DisputesView";

const dispute = (over: Partial<StaffDispute> = {}): StaffDispute => ({
  order_id: "req-1",
  order_number: "APR-1018",
  customer: "kiki.adeyemi",
  designer: "tunde.o",
  disputed_by: "customer",
  reason: "not_as_described",
  detail: "Colours differ from the reference photos.",
  currency: "NGN",
  amount_cents: 3_000_000,
  fee_cents: 300_000,
  payment_state: "held",
  opened_at: new Date().toISOString(),
  post_caption: "Costume set",
  post_thumb_url: null,
  ...over,
});

beforeEach(() => {
  repo.disputes.mockReset();
  repo.resolveDispute.mockReset().mockResolvedValue({});
  showToast.mockReset();
});

describe("split", () => {
  it("gives each side its share, with the fee on what the designer gets", () => {
    const d = { amount_cents: 100_000 };
    expect(split(d, "delivered", 0)).toEqual({
      refund: 0,
      designer: 90_000,
      fee: 10_000,
    });
    expect(split(d, "refunded", 0)).toEqual({
      refund: 100_000,
      designer: 0,
      fee: 0,
    });
    expect(split(d, "partial_refund", 30_000)).toEqual({
      refund: 30_000,
      designer: 63_000,
      fee: 7_000,
    });
  });
});

describe("DisputesView", () => {
  it("shows a skeleton, then each dispute with its held payment", async () => {
    repo.disputes.mockResolvedValue({
      items: [
        dispute(),
        dispute({
          order_id: "req-2",
          order_number: "APR-1019",
          chargeback: "open",
        }),
      ],
      next_cursor: null,
    });
    render(<DisputesView />);
    expect(screen.getByRole("status", { name: "Loading" })).toBeInTheDocument();
    const rows = await screen.findAllByTestId("dispute-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("APR-1018 · Costume set");
    expect(rows[0]).toHaveTextContent("Not as described");
    expect(rows[0]).toHaveTextContent("Colours differ");
    expect(rows[0]).toHaveTextContent("Held ₦30,000");
    expect(rows[1]).toHaveTextContent("card issuer also disputes");
  });

  it("a card dispute alone is listed with its label and has no Settle", async () => {
    repo.disputes.mockResolvedValue({
      items: [
        dispute({
          order_id: "req-9",
          order_number: "APR-1090",
          chargeback: "open",
          order_status: "shipped",
          reason: "card_dispute",
          detail: null,
          disputed_by: "card issuer",
        }),
        dispute({ order_status: "disputed" }),
      ],
      next_cursor: null,
    });
    render(<DisputesView />);
    const rows = await screen.findAllByTestId("dispute-row");
    expect(
      within(rows[0]!).getByTestId("card-dispute-label"),
    ).toHaveTextContent("Card dispute");
    expect(rows[0]).toHaveTextContent("The card issuer disputed this payment");
    expect(
      within(rows[0]!).queryByRole("button", { name: "Settle" }),
    ).not.toBeInTheDocument();
    expect(
      within(rows[1]!).getByRole("button", { name: "Settle" }),
    ).toBeInTheDocument();
    expect(
      within(rows[1]!).queryByTestId("card-dispute-label"),
    ).not.toBeInTheDocument();
  });

  it("an empty list, a refusal and a failure each have their own panel", async () => {
    repo.disputes.mockResolvedValueOnce({ items: [], next_cursor: null });
    const { unmount } = render(<DisputesView />);
    expect(await screen.findByText("No disputes open")).toBeInTheDocument();
    unmount();
    repo.disputes.mockRejectedValueOnce(
      new ApiError("forbidden", "Moderation is staff-only", 403),
    );
    const view = render(<DisputesView />);
    expect(
      await screen.findByText("Disputes are for Apparule staff"),
    ).toBeInTheDocument();
    view.unmount();
    repo.disputes.mockRejectedValueOnce(new Error("down"));
    render(<DisputesView />);
    expect(
      await screen.findByText("Couldn’t load the disputes"),
    ).toBeInTheDocument();
  });

  async function openSettle() {
    repo.disputes.mockResolvedValue({ items: [dispute()], next_cursor: null });
    render(<DisputesView />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Settle" }),
    );
    return screen.getByRole("dialog");
  }

  it("releases to the designer", async () => {
    const dialog = await openSettle();
    expect(within(dialog).getByTestId("settle-split")).toHaveTextContent(
      "Shopper ₦0 · Designer ₦27,000 · Fee ₦3,000",
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Settle" }),
    );
    await waitFor(() =>
      expect(repo.resolveDispute).toHaveBeenCalledWith(
        "req-1",
        "delivered",
        undefined,
      ),
    );
    await waitFor(() =>
      expect(screen.queryByTestId("dispute-row")).not.toBeInTheDocument(),
    );
    expect(showToast).toHaveBeenCalledWith({
      kind: "success",
      message: "Dispute on APR-1018 settled.",
    });
  });

  it("refunds in full", async () => {
    const dialog = await openSettle();
    await userEvent.click(
      within(dialog).getByRole("radio", { name: /Refund in full/ }),
    );
    expect(within(dialog).getByTestId("settle-split")).toHaveTextContent(
      "Shopper ₦30,000 · Designer ₦0",
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Settle" }),
    );
    await waitFor(() =>
      expect(repo.resolveDispute).toHaveBeenCalledWith(
        "req-1",
        "refunded",
        undefined,
      ),
    );
  });

  it("refunds in part with an amount, and refuses one that is not between 0 and the payment", async () => {
    const dialog = await openSettle();
    await userEvent.click(
      within(dialog).getByRole("radio", { name: /Refund in part/ }),
    );
    const settle = within(dialog).getByRole("button", { name: "Settle" });
    expect(settle).toBeDisabled();
    const field = within(dialog).getByLabelText("Refund to the shopper");
    for (const bad of ["0", "30,000", "45,000"]) {
      await userEvent.clear(field);
      await userEvent.type(field, bad);
      expect(settle).toBeDisabled();
    }
    await userEvent.clear(field);
    await userEvent.type(field, "10,000");
    expect(settle).toBeEnabled();
    expect(within(dialog).getByTestId("settle-split")).toHaveTextContent(
      "Shopper ₦10,000 · Designer ₦18,000 · Fee ₦2,000",
    );
    await userEvent.click(settle);
    await waitFor(() =>
      expect(repo.resolveDispute).toHaveBeenCalledWith(
        "req-1",
        "partial_refund",
        1_000_000,
      ),
    );
  });

  it("a settlement that fails stays on the list and says so", async () => {
    repo.resolveDispute.mockRejectedValue(new Error("x"));
    const dialog = await openSettle();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Settle" }),
    );
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn't settle — try again.",
      }),
    );
    expect(screen.getByTestId("dispute-row")).toBeInTheDocument();
  });
});
