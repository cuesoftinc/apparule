// Staff money outcomes: the table, the resolve step and every state.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { StaffMoneyOutcome } from "@/models";
import { ApiError } from "@/lib/api";

const repo = vi.hoisted(() => ({
  moneyOutcomes: vi.fn(),
  resolveMoney: vi.fn(),
  resendPayout: vi.fn(),
}));
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: repo,
}));
const showToast = vi.fn();
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn() }),
}));

import { MoneyOutcomesView } from "./MoneyOutcomesView";

const outcome = (over: Partial<StaffMoneyOutcome> = {}): StaffMoneyOutcome => ({
  id: "mo-1",
  kind: "payout_failed",
  attention: null,
  reason: "provider_declined",
  order_id: "req-1",
  order_number: "APR-1042",
  campaign_id: null,
  amount_cents: 3_000_000,
  currency: "NGN",
  created_at: new Date(Date.now() - 3 * 24 * 60 * 60 * 1000).toISOString(),
  resolved_at: null,
  resolved_note: null,
  can_resend: false,
  check_provider_first: false,
  ...over,
});

const page = (items: StaffMoneyOutcome[]) => ({ items, next_cursor: null });

beforeEach(() => {
  repo.moneyOutcomes.mockReset();
  repo.resolveMoney.mockReset().mockResolvedValue(outcome());
  showToast.mockReset();
  repo.resendPayout.mockReset().mockResolvedValue({ attempt: 1 });
});

describe("MoneyOutcomesView", () => {
  it("shows a skeleton while loading, then kind, order, amount and age", async () => {
    repo.moneyOutcomes.mockResolvedValue(
      page([
        outcome(),
        outcome({
          id: "mo-2",
          kind: "ad_charge_rejected",
          order_id: null,
          order_number: null,
          campaign_id: "camp-1",
          attention: "refund_needed",
        }),
      ]),
    );
    render(<MoneyOutcomesView />);
    expect(screen.getByTestId("money-skeleton")).toBeInTheDocument();
    const rows = await screen.findAllByTestId("money-row");
    expect(rows).toHaveLength(2);
    expect(within(rows[0]).getByText("Payout failed")).toBeInTheDocument();
    expect(within(rows[0]).getByText("APR-1042")).toBeInTheDocument();
    expect(rows[0]).toHaveTextContent("₦30,000");
    expect(rows[0]).toHaveTextContent("3d ago");
    expect(within(rows[1]).getByText("Ad campaign")).toBeInTheDocument();
    expect(within(rows[1]).getByText("Refund owed")).toBeInTheDocument();
    for (const head of ["Kind", "Order", "Amount", "Age"]) {
      expect(
        screen.getByRole("columnheader", { name: head }),
      ).toBeInTheDocument();
    }
  });

  it("resolve needs a note, sends it, and the row leaves", async () => {
    const user = userEvent.setup();
    repo.moneyOutcomes.mockResolvedValue(page([outcome()]));
    render(<MoneyOutcomesView />);
    await user.click(await screen.findByRole("button", { name: "Resolve" }));
    const dialog = await screen.findByRole("dialog");
    const submit = within(dialog).getByRole("button", { name: "Resolve" });
    expect(submit).toBeDisabled();
    await user.type(
      within(dialog).getByLabelText("Resolution note"),
      "  Paid out by hand  ",
    );
    expect(submit).toBeEnabled();
    await user.click(submit);
    await waitFor(() =>
      expect(repo.resolveMoney).toHaveBeenCalledWith(
        "mo-1",
        "Paid out by hand",
      ),
    );
    await waitFor(() =>
      expect(screen.queryByTestId("money-row")).not.toBeInTheDocument(),
    );
    expect(showToast).toHaveBeenCalledWith(
      expect.objectContaining({ kind: "success" }),
    );
  });

  it("a note of spaces alone cannot be sent", async () => {
    const user = userEvent.setup();
    repo.moneyOutcomes.mockResolvedValue(page([outcome()]));
    render(<MoneyOutcomesView />);
    await user.click(await screen.findByRole("button", { name: "Resolve" }));
    const dialog = await screen.findByRole("dialog");
    await user.type(within(dialog).getByLabelText("Resolution note"), "   ");
    expect(
      within(dialog).getByRole("button", { name: "Resolve" }),
    ).toBeDisabled();
  });

  it("someone else's resolve drops the row and says so", async () => {
    const user = userEvent.setup();
    repo.moneyOutcomes.mockResolvedValue(page([outcome()]));
    repo.resolveMoney.mockRejectedValue(
      new ApiError("already_resolved", "Already resolved", 409),
    );
    render(<MoneyOutcomesView />);
    await user.click(await screen.findByRole("button", { name: "Resolve" }));
    const dialog = await screen.findByRole("dialog");
    await user.type(within(dialog).getByLabelText("Resolution note"), "Done");
    await user.click(within(dialog).getByRole("button", { name: "Resolve" }));
    await waitFor(() =>
      expect(screen.queryByTestId("money-row")).not.toBeInTheDocument(),
    );
    expect(showToast).toHaveBeenCalledWith(
      expect.objectContaining({
        kind: "error",
        message: "Someone already resolved this one.",
      }),
    );
  });

  it("a failed resolve keeps the row and the sheet", async () => {
    const user = userEvent.setup();
    repo.moneyOutcomes.mockResolvedValue(page([outcome()]));
    repo.resolveMoney.mockRejectedValue(new Error("boom"));
    render(<MoneyOutcomesView />);
    await user.click(await screen.findByRole("button", { name: "Resolve" }));
    const dialog = await screen.findByRole("dialog");
    await user.type(within(dialog).getByLabelText("Resolution note"), "Done");
    await user.click(within(dialog).getByRole("button", { name: "Resolve" }));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith(
        expect.objectContaining({ kind: "error" }),
      ),
    );
    expect(screen.getByTestId("money-row")).toBeInTheDocument();
    expect(screen.getByRole("dialog")).toBeInTheDocument();
  });

  it("says when nothing needs a person", async () => {
    repo.moneyOutcomes.mockResolvedValue(page([]));
    render(<MoneyOutcomesView />);
    expect(
      await screen.findByText("Nothing needs a person"),
    ).toBeInTheDocument();
  });

  it("shows the no-access panel to anyone who is not staff", async () => {
    repo.moneyOutcomes.mockRejectedValue(
      new ApiError("forbidden", "Staff only", 403),
    );
    render(<MoneyOutcomesView />);
    expect(
      await screen.findByText("Money outcomes are for Apparule staff"),
    ).toBeInTheDocument();
    expect(screen.queryByTestId("money-row")).not.toBeInTheDocument();
  });

  it("offers Resend Payout only on a failed payout, and sends it once confirmed", async () => {
    repo.moneyOutcomes.mockResolvedValue(
      page([
        outcome({ id: "mo-1", can_resend: true }),
        outcome({ id: "mo-2", kind: "refund_failed", order_number: "APR-1" }),
      ]),
    );
    render(<MoneyOutcomesView />);
    const rows = await screen.findAllByTestId("money-row");
    expect(within(rows[1]).queryByText("Resend Payout")).toBeNull();
    await userEvent.click(within(rows[0]).getByText("Resend Payout"));
    expect(repo.resendPayout).not.toHaveBeenCalled();
    const dialog = await screen.findByRole("dialog");
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Resend Payout" }),
    );
    await waitFor(() => expect(repo.resendPayout).toHaveBeenCalledWith("mo-1"));
    expect(repo.resendPayout).toHaveBeenCalledTimes(1);
    await waitFor(() =>
      expect(screen.getAllByTestId("money-row")).toHaveLength(1),
    );
  });

  it("says to check at the provider first on an ambiguous failure, with no resend button", async () => {
    repo.moneyOutcomes.mockResolvedValue(
      page([outcome({ check_provider_first: true, reason: "provider_error" })]),
    );
    render(<MoneyOutcomesView />);
    const row = await screen.findByTestId("money-row");
    expect(within(row).getByText("Check at the provider first")).toBeTruthy();
    expect(within(row).queryByText("Resend Payout")).toBeNull();
  });
});
