import { expectGlyph } from "@/components/ui/test-glyph";
import { CreditCard } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import {
  fixtureCampaign,
  fixtureRateCard,
  fixtureReceipt,
  fixtureEstimate,
} from "./fixtures";

const campaign = vi.fn();
const update = vi.fn();
const pay = vi.fn();
const verify = vi.fn();
const end = vi.fn();
const receipts = vi.fn();
const rateCard = vi.fn();
const estimate = vi.fn();
vi.mock("@/models/repositories/ads-repo", () => ({
  adsRepo: {
    campaign: (...a: unknown[]) => campaign(...a),
    report: vi.fn().mockResolvedValue(null),
    update: (...a: unknown[]) => update(...a),
    pay: (...a: unknown[]) => pay(...a),
    verifyPayment: (...a: unknown[]) => verify(...a),
    end: (...a: unknown[]) => end(...a),
    pause: vi.fn(),
    resume: vi.fn(),
    receipts: (...a: unknown[]) => receipts(...a),
    rateCard: (...a: unknown[]) => rateCard(...a),
    estimate: (...a: unknown[]) => estimate(...a),
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      username: "amara.designs",
      profile_location: { city: "Lagos", state: "Lagos", country: "NG" },
    },
  }),
}));
const push = vi.fn();
const openCheckout = vi.fn();
vi.mock("@/lib/paystack", () => ({
  openCheckout: (...a: unknown[]) => openCheckout(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { AddBudgetScreen } from "./AddBudgetScreen";
import { AdReceiptsScreen } from "./AdReceiptsScreen";
import { CampaignPaymentScreen } from "./CampaignPaymentScreen";
import { CampaignReviewScreen } from "./CampaignReviewScreen";
import { EndCampaignScreen } from "./EndCampaignScreen";

const withStatus = (status: string, extra = {}) => ({
  ...fixtureCampaign,
  status,
  ...extra,
});

beforeEach(() => {
  push.mockReset();
  openCheckout.mockReset().mockResolvedValue("paid");
  campaign.mockReset().mockResolvedValue(fixtureCampaign);
  update.mockReset().mockResolvedValue(fixtureCampaign);
  pay.mockReset().mockResolvedValue({
    campaign: fixtureCampaign,
    checkout: {
      provider: "paystack",
      reference: "adc_1",
      amount_minor: 1_343_750,
      currency: "NGN",
    },
  });
  verify
    .mockReset()
    .mockResolvedValue({ ...fixtureCampaign, paid: true, status: "scheduled" });
  end.mockReset();
  receipts
    .mockReset()
    .mockResolvedValue({ items: [fixtureReceipt], next_cursor: null });
  rateCard.mockReset().mockResolvedValue(fixtureRateCard);
  estimate.mockReset().mockResolvedValue(fixtureEstimate);
});

describe("CampaignReviewScreen (AD11)", () => {
  it("In Review says it is being checked and what is checked", async () => {
    campaign.mockResolvedValue(withStatus("in_review"));
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(await screen.findByText("Under Review")).toBeInTheDocument();
    expect(screen.getByText("The post shows fashion work")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Back to Campaigns" }),
    ).toHaveAttribute("href", "/dashboard/ads");
  });

  it("Approved offers Pay Now before anything is charged", async () => {
    campaign.mockResolvedValue(withStatus("approved", { paid: false }));
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(
      await screen.findByRole("heading", { name: "Approved" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Pay Now" })).toHaveAttribute(
      "href",
      "/dashboard/ads/camp-ankara-suit/pay",
    );
  });

  it("an approved and paid campaign names the day it goes live", async () => {
    campaign.mockResolvedValue(
      withStatus("scheduled", { starts_at: "2026-12-10T09:00:00.000Z" }),
    );
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(
      await screen.findByText("Your ad goes live on 10 Dec at 09:00"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "View Campaign" }),
    ).toBeInTheDocument();
  });

  it("Rejected gives the reason in plain words and a way to edit", async () => {
    campaign.mockResolvedValue(
      withStatus("rejected", {
        creative: {
          ...fixtureCampaign.creative,
          rejection_reason: "low_quality",
        },
      }),
    );
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(
      await screen.findByRole("heading", { name: "Needs Changes" }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("rejection-reason")).toHaveTextContent(
      "The picture is too blurry or too small.",
    );
    expect(screen.getByRole("link", { name: "Edit Ad" })).toHaveAttribute(
      "href",
      "/dashboard/ads/new/creative?edit=camp-ankara-suit",
    );
  });

  it("keeps checking while it is in review and shows the result when it lands", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    campaign
      .mockResolvedValueOnce(withStatus("in_review"))
      .mockResolvedValue(withStatus("approved", { paid: false }));
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(await screen.findByText("Under Review")).toBeInTheDocument();
    await vi.advanceTimersByTimeAsync(2100);
    expect(
      await screen.findByRole("heading", { name: "Approved" }),
    ).toBeInTheDocument();
    vi.useRealTimers();
  });

  it("a review that cannot load offers Try Again", async () => {
    campaign.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    const user = userEvent.setup();
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(
      await screen.findByText("Couldn’t load the review"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByRole("link", { name: "View Campaign" }),
    ).toBeInTheDocument();
  });

  it("shows bones while the review loads", () => {
    campaign.mockReturnValue(new Promise(() => undefined));
    render(<CampaignReviewScreen id="camp-ankara-suit" />);
    expect(
      screen.getByRole("status", { name: "Checking your ad" }),
    ).toBeInTheDocument();
  });
});

describe("CampaignPaymentScreen (AD12)", () => {
  const approved = () => withStatus("approved", { paid: false });

  it("shows the budget, 7.5% VAT on top and the total to pay", async () => {
    campaign.mockResolvedValue(approved());
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    const summary = await screen.findByTestId("ad-summary");
    expect(summary).toHaveTextContent("Budget₦12,500.00");
    expect(summary).toHaveTextContent(
      "VAT 7.5% (advertiser in Nigeria)₦937.50",
    );
    expect(
      screen.getByRole("button", { name: "Pay ₦13,437.50" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Card details are entered with our payment provider."),
    ).toBeInTheDocument();
  });

  it("paying charges once, verifies and then shows the receipt", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(approved());
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦13,437.50" }),
    );
    expect(pay).toHaveBeenCalledWith("camp-ankara-suit");
    expect(verify).toHaveBeenCalledWith("camp-ankara-suit", "adc_1");
    expect(await screen.findByText(/Payment received/)).toBeInTheDocument();
    expect(await screen.findByTestId("receipt-row")).toHaveTextContent(
      "R-2041",
    );
    expect(
      screen.getByRole("link", { name: "View Campaign" }),
    ).toBeInTheDocument();
  });

  it("opens the provider's checkout with the amount to pay, and a closed popup charges nothing", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(approved());
    openCheckout.mockResolvedValueOnce("cancelled");
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦13,437.50" }),
    );
    await waitFor(() => expect(openCheckout).toHaveBeenCalled());
    expect(openCheckout.mock.calls[0][0]).toMatchObject({
      reference: "adc_1",
      amount_cents: 1_343_750,
      currency: "NGN",
    });
    expect(verify).not.toHaveBeenCalled();
    expect(
      await screen.findByRole("button", { name: "Pay ₦13,437.50" }),
    ).toBeEnabled();
  });

  it("a payment that does not go through says so and can be tried again", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(approved());
    verify.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦13,437.50" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Payment didn’t go through",
    );
    await user.click(screen.getByRole("button", { name: "Pay ₦13,437.50" }));
    expect(await screen.findByText(/Payment received/)).toBeInTheDocument();
  });

  it("a currency whose provider has no keys cannot be paid yet", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(approved());
    pay.mockRejectedValue(new ApiError("provider_unavailable", "x", 502));
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦13,437.50" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Payment isn’t available for Nigerian Naira (₦) yet",
    );
    expect(
      screen.getByRole("button", { name: "Pay ₦13,437.50" }),
    ).toBeDisabled();
  });

  it("a campaign still in review has nothing to pay yet", async () => {
    campaign.mockResolvedValue(withStatus("in_review", { paid: false }));
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    expect(await screen.findByText("Nothing to pay yet")).toBeInTheDocument();
    expect(screen.queryByTestId("pay-box")).not.toBeInTheDocument();
  });

  it("paying shows the spinner state while the charge is in flight", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(approved());
    pay.mockReturnValue(new Promise(() => undefined));
    render(<CampaignPaymentScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦13,437.50" }),
    );
    await waitFor(() =>
      expect(screen.getByTestId("pay-box")).toHaveAttribute(
        "data-state",
        "paying",
      ),
    );
    expect(screen.getByRole("button")).toBeDisabled();
  });
});

describe("EndCampaignScreen (AD14)", () => {
  it("says what ending does, with the refund in the campaign's currency", async () => {
    render(<EndCampaignScreen id="camp-ankara-suit" />);
    expect(
      await screen.findByText("Your ad stops showing right away"),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        "Unspent ₦4,100 is refunded to your original payment method within 1 business day.",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByText("You cannot restart an ended campaign"),
    ).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Keep Running" })).toHaveAttribute(
      "href",
      "/dashboard/ads/camp-ankara-suit",
    );
  });

  it("End Campaign ends it and goes back to the campaign", async () => {
    const user = userEvent.setup();
    end.mockResolvedValue(withStatus("ended"));
    render(<EndCampaignScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "End Campaign" }),
    );
    expect(end).toHaveBeenCalledWith("camp-ankara-suit");
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/ads/camp-ankara-suit"),
    );
  });

  it("an end that fails says so and can be tried again", async () => {
    const user = userEvent.setup();
    end.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    end.mockResolvedValueOnce(withStatus("ended"));
    render(<EndCampaignScreen id="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "End Campaign" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn't end the campaign",
    );
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    await waitFor(() => expect(push).toHaveBeenCalled());
  });

  it("an ended campaign has nothing left to end", async () => {
    campaign.mockResolvedValue(withStatus("ended"));
    render(<EndCampaignScreen id="camp-ankara-suit" />);
    expect(
      await screen.findByText("This campaign has already ended"),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "End Campaign" }),
    ).not.toBeInTheDocument();
  });
});

describe("AddBudgetScreen (AD14)", () => {
  const budgetCampaign = () =>
    withStatus("budget_used", { spent_minor: 1_250_000 });

  it("a feed-only campaign starts on the feed minimum", async () => {
    campaign.mockResolvedValue({ ...budgetCampaign(), placements: ["feed"] });
    render(<AddBudgetScreen id="camp-ankara-suit" />);
    await screen.findByDisplayValue("12,500");
  });

  it("a campaign with a story starts on the story minimum, as the estimate holds", async () => {
    campaign.mockResolvedValue(budgetCampaign());
    render(<AddBudgetScreen id="camp-ankara-suit" />);
    await screen.findByDisplayValue("15,000");
    expect(
      await screen.findByRole("button", { name: "Pay ₦16,125.00" }),
    ).toBeEnabled();
    expect(screen.queryByText(/Add at least/)).toBeNull();
  });

  it("an amount under the minimum is refused and cannot be paid", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(budgetCampaign());
    render(<AddBudgetScreen id="camp-ankara-suit" />);
    const field = await screen.findByRole("textbox", { name: "Extra Budget" });
    await screen.findByDisplayValue("15,000");
    await user.clear(field);
    await user.type(field, "5000");
    expect(
      await screen.findByText("Enter at least 15,000"),
    ).toBeInTheDocument();
    expect(
      await screen.findByText("Add at least ₦15,000 to extend your ad."),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Pay ₦5,375.00" }),
    ).toBeDisabled();
  });

  it("adds the budget as a second charge with VAT and shows the result", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(budgetCampaign());
    render(<AddBudgetScreen id="camp-ankara-suit" />);
    await screen.findByDisplayValue("15,000");
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦16,125.00" }),
    );
    expect(update).toHaveBeenCalledWith("camp-ankara-suit", {
      budget_minor: 2_750_000,
    });
    expect(pay).toHaveBeenCalledWith("camp-ankara-suit");
    expect(await screen.findByText(/Payment received/)).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "View Campaign" }),
    ).toBeInTheDocument();
  });

  it("a budget the server will not add says so and charges nothing", async () => {
    const user = userEvent.setup();
    campaign.mockResolvedValue(budgetCampaign());
    update.mockRejectedValue(new ApiError("budget_too_low", "x", 422));
    render(<AddBudgetScreen id="camp-ankara-suit" />);
    await screen.findByDisplayValue("15,000");
    await user.click(
      await screen.findByRole("button", { name: "Pay ₦16,125.00" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t add the budget",
    );
    expect(pay).not.toHaveBeenCalled();
  });

  it("works out the estimate for the extra amount", async () => {
    campaign.mockResolvedValue(budgetCampaign());
    render(<AddBudgetScreen id="camp-ankara-suit" />);
    expect(await screen.findByText("1.0k")).toBeInTheDocument();
    expect(estimate).toHaveBeenCalledWith(
      expect.objectContaining({ budget_minor: 1_500_000, currency: "NGN" }),
    );
  });
});

describe("AdReceiptsScreen (AD15)", () => {
  const many = () => ({
    items: [
      fixtureReceipt,
      {
        ...fixtureReceipt,
        id: "r2",
        number: "R-2043",
        currency: "USD",
        amount_minor: 2500,
        vat_rate_bp: 0,
        vat_minor: 0,
      },
    ],
    next_cursor: null,
  });

  it("lists each payment in its own currency with the VAT note", async () => {
    receipts.mockResolvedValue(many());
    render(<AdReceiptsScreen />);
    const rows = await screen.findAllByTestId("receipt-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("₦13,437.50");
    expect(rows[0]).toHaveTextContent(
      "4 Dec 2026 · R-2041 · VAT 7.5% included",
    );
    expect(rows[1]).toHaveTextContent("$25");
    expect(rows[1]).toHaveTextContent("VAT 0% (zero-rated)");
  });

  it("a currency chip filters the rows", async () => {
    const user = userEvent.setup();
    receipts.mockResolvedValue(many());
    render(<AdReceiptsScreen />);
    await screen.findAllByTestId("receipt-row");
    await user.click(screen.getByRole("button", { name: "Receipts in $" }));
    expect(screen.getAllByTestId("receipt-row")).toHaveLength(1);
    await user.click(screen.getByRole("button", { name: "Receipts in £" }));
    expect(screen.queryByTestId("receipt-row")).not.toBeInTheDocument();
    expect(
      screen.getByText("No receipts in this currency"),
    ).toBeInTheDocument();
  });

  it("no payments yet says so", async () => {
    receipts.mockResolvedValue({ items: [], next_cursor: null });
    render(<AdReceiptsScreen />);
    expect(await screen.findByText("No receipts yet")).toBeInTheDocument();
    expectGlyph(document.body, CreditCard);
  });

  it("receipts that fail to load offer Try Again", async () => {
    receipts.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    const user = userEvent.setup();
    render(<AdReceiptsScreen />);
    expect(
      await screen.findByText("Couldn’t load receipts"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findAllByTestId("receipt-row")).toHaveLength(1);
  });

  it("shows bones while the receipts load", () => {
    receipts.mockReturnValue(new Promise(() => undefined));
    render(<AdReceiptsScreen />);
    expect(
      screen.getByRole("status", { name: "Loading receipts" }),
    ).toBeInTheDocument();
  });
});
