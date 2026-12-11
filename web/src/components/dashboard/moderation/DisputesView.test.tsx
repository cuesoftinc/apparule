// Staff disputes: the list, the three settlements and their guards.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { StaffDispute } from "@/models";
import { ApiError } from "@/lib/api";

const repo = vi.hoisted(() => ({
  disputes: vi.fn(),
  resolveDispute: vi.fn(),
  disputeOrder: vi.fn(),
  disputeMessages: vi.fn(),
  postDisputeMessage: vi.fn(),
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
  repo.disputeOrder.mockReset();
  repo.disputeMessages.mockReset();
  repo.postDisputeMessage.mockReset();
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

  /** The settle sheet asks twice: choose and continue, then confirm. */
  async function confirmSettle(dialog: HTMLElement) {
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Continue" }),
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Settle" }),
    );
  }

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
    await confirmSettle(dialog);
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
    await confirmSettle(dialog);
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
    const settle = within(dialog).getByRole("button", { name: "Continue" });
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
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Settle" }),
    );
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
    await confirmSettle(dialog);
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn't settle — try again.",
      }),
    );
    expect(screen.getByTestId("dispute-row")).toBeInTheDocument();
  });
  it("nothing is sent until the confirm step, and Back returns to the choice", async () => {
    const dialog = await openSettle();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Continue" }),
    );
    expect(within(dialog).getByTestId("settle-confirm")).toHaveTextContent(
      "Settle order APR-1018 this way?",
    );
    expect(repo.resolveDispute).not.toHaveBeenCalled();
    expect(within(dialog).queryByRole("radiogroup")).not.toBeInTheDocument();
    await userEvent.click(within(dialog).getByRole("button", { name: "Back" }));
    expect(within(dialog).getByRole("radiogroup")).toBeInTheDocument();
    expect(repo.resolveDispute).not.toHaveBeenCalled();
  });
});

describe("DisputesView details and thread", () => {
  const order = {
    id: "req-1",
    order_number: "APR-1018",
    post: { id: "p1", caption: "Costume set", thumb_url: "" },
    customer: { id: "acc-c", username: "kiki.adeyemi", avatar_url: null },
    designer: { id: "des-1", username: "tunde.o", avatar_url: null },
    delivery: { city: "Lagos", state: "Lagos", country: "NG" },
    snapshot: {
      id: "s1",
      request_id: "req-1",
      values: {
        measurements: [
          { name: "waist", value_cm: 72 },
          { name: "bust", value_cm: 90 },
        ],
      },
      created_at: new Date().toISOString(),
    },
  };
  const msg = (over: Record<string, unknown>) => ({
    id: "m1",
    request_id: "req-1",
    author_id: "acc-c",
    body: "The colours differ",
    image_url: null,
    created_at: new Date().toISOString(),
    ...over,
  });

  async function openDetails(status = "disputed") {
    repo.disputes.mockResolvedValue({
      items: [dispute({ order_status: status })],
      next_cursor: null,
    });
    repo.disputeOrder.mockResolvedValue(order);
    repo.disputeMessages.mockResolvedValue({
      items: [
        msg({}),
        msg({ id: "m2", author_id: "des-1", body: "They match the photos" }),
        msg({
          id: "m3",
          author_id: "support",
          staff: true,
          body: "Looking at the photos",
        }),
      ],
      next_cursor: null,
    });
    render(<DisputesView />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Details" }),
    );
    return screen.getByRole("dialog");
  }

  it("shows the order, its measurements and the thread with each author", async () => {
    const dialog = await openDetails();
    expect(
      await within(dialog).findByTestId("dispute-measurements"),
    ).toHaveTextContent("waist72 cm");
    expect(dialog).toHaveTextContent("Lagos, Lagos, NG");
    const thread = within(dialog).getByTestId("dispute-thread");
    const rows = within(thread).getAllByRole("listitem");
    expect(rows).toHaveLength(3);
    expect(rows[0]).toHaveTextContent("kiki.adeyemi");
    expect(rows[1]).toHaveTextContent("tunde.o");
    expect(rows[2]).toHaveTextContent("Support");
    expect(rows[2]).toHaveAttribute("data-staff", "true");
    expect(dialog).toHaveTextContent("kept in the audit trail");
  });

  it("posts into the thread and clears the box", async () => {
    const dialog = await openDetails();
    const box = await within(dialog).findByLabelText("Message");
    const send = within(dialog).getByRole("button", { name: "Send" });
    expect(send).toBeDisabled();
    repo.postDisputeMessage.mockResolvedValue(
      msg({ id: "m4", author_id: "support", staff: true, body: "Hello both" }),
    );
    await userEvent.type(box, "  Hello both ");
    await userEvent.click(send);
    await waitFor(() =>
      expect(repo.postDisputeMessage).toHaveBeenCalledWith(
        "req-1",
        "Hello both",
      ),
    );
    expect(await within(dialog).findByText("Hello both")).toBeInTheDocument();
    expect(box).toHaveValue("");
  });

  it("a failed send says so and keeps the text", async () => {
    const dialog = await openDetails();
    repo.postDisputeMessage.mockRejectedValue(new Error("x"));
    const box = await within(dialog).findByLabelText("Message");
    await userEvent.type(box, "Hello");
    await userEvent.click(within(dialog).getByRole("button", { name: "Send" }));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn’t send — try again.",
      }),
    );
    expect(box).toHaveValue("Hello");
  });

  it("a card dispute alone can be read but not written into or settled", async () => {
    const dialog = await openDetails("shipped");
    await within(dialog).findByTestId("dispute-thread");
    expect(within(dialog).queryByLabelText("Message")).not.toBeInTheDocument();
    expect(
      within(dialog).queryByRole("button", { name: "Settle" }),
    ).not.toBeInTheDocument();
  });

  it("Settle in the details opens the settle sheet", async () => {
    const dialog = await openDetails();
    await userEvent.click(
      await within(dialog).findByRole("button", { name: "Settle" }),
    );
    expect(
      await screen.findByRole("radiogroup", { name: "How to settle" }),
    ).toBeInTheDocument();
  });

  it("a failed load offers Try Again", async () => {
    repo.disputes.mockResolvedValue({
      items: [dispute()],
      next_cursor: null,
    });
    repo.disputeOrder.mockRejectedValueOnce(new Error("down"));
    repo.disputeMessages.mockResolvedValue({ items: [], next_cursor: null });
    render(<DisputesView />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Details" }),
    );
    expect(
      await screen.findByText("Couldn’t load this order"),
    ).toBeInTheDocument();
    repo.disputeOrder.mockResolvedValue(order);
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("dispute-thread")).toBeInTheDocument();
  });
});
