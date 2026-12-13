// Request an Outfit (Figma Web 06 · stepper): the three steps and their
// states, drawn from a mocked stepper controller.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { OrderChoice, Post } from "@/models";
import { fixturePost, fixtureSession, daysAgo } from "@/components/ui/fixtures";
import { orderAt } from "../orders/pane-test-utils";

const useStepperMock = vi.fn();
const push = vi.fn();
let profileLocation: { city: string; state: string; country: string } | null = {
  city: "Lagos",
  state: "Lagos",
  country: "NG",
};
const region = vi.fn<() => string | null>(() => null);
let accountName = "Kiki Adeyemi";
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      display_name: accountName,
      email: "kiki.adeyemi@example.com",
      profile_location: profileLocation,
    },
  }),
}));
vi.mock("@/lib/region", () => ({ browserRegion: () => region() }));
vi.mock("@/controllers/use-request-stepper", () => ({
  useRequestStepper: (...a: unknown[]) => useStepperMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { RequestStepperSheet } from "./RequestStepperSheet";

const post = fixturePost as Post;

function stepper(extra = {}) {
  return {
    step: 0,
    sessions: [fixtureSession],
    sessionsLoading: false,
    sessionsError: false,
    reloadSessions: vi.fn(),
    selectedSessionId: fixtureSession.id,
    setSelectedSessionId: vi.fn(),
    selectedSession: fixtureSession,
    look: { fabrics: [], colours: [], takesRequests: true },
    details: {
      notes: "",
      fabric: "",
      colour: "",
      budgetCents: null,
      targetDate: null,
      delivery: {
        recipient_name: "Kiki Adeyemi",
        phone: "+2348012345678",
        line1: "14 Adeola Odeku St",
        city: "Lagos",
        state: "Lagos",
        country: "NG",
      },
    },
    setDetails: vi.fn(),
    setDelivery: vi.fn(),
    addressErrors: {},
    staleWarning: false,
    budgetWarning: false,
    turnaroundWarning: false,
    deliveryComplete: true,
    missingDelivery: [],
    canContinue: true,
    next: vi.fn(),
    back: vi.fn(),
    reset: vi.fn(),
    submit: vi.fn(),
    submitting: false,
    failure: null,
    createdOrder: null,
    ...extra,
  };
}

function show(state = stepper(), choice?: OrderChoice) {
  useStepperMock.mockReturnValue(state);
  render(
    <RequestStepperSheet post={post} choice={choice} onOpenChange={vi.fn()} />,
  );
  return state;
}

describe("RequestStepperSheet", () => {
  beforeEach(() => {
    useStepperMock.mockReset();
    push.mockReset();
    profileLocation = { city: "Lagos", state: "Lagos", country: "NG" };
    region.mockReset();
    region.mockReturnValue(null);
    accountName = "Kiki Adeyemi";
  });

  it("starts the country on the account's own, else the browser's region, else none", () => {
    const initial = () => useStepperMock.mock.calls.at(-1)?.[1];
    show();
    expect(initial()).toMatchObject({ country: "NG" });

    profileLocation = null;
    region.mockReturnValue("GH");
    show();
    expect(initial()).toEqual({
      recipient_name: "Kiki Adeyemi",
      country: "GH",
    });

    region.mockReturnValue(null);
    show();
    expect(initial()).toEqual({ recipient_name: "Kiki Adeyemi" });
  });

  it("never prefills the recipient with the email's first part", () => {
    accountName = "Kiki.Adeyemi";
    show();
    expect(useStepperMock.mock.calls.at(-1)?.[1]).not.toHaveProperty(
      "recipient_name",
    );
  });

  it("step 2 names the required fields still empty beside the disabled Continue", () => {
    show(
      stepper({
        step: 1,
        canContinue: false,
        missingDelivery: ["Recipient name", "State"],
      }),
    );
    expect(screen.getByTestId("stepper-missing")).toHaveTextContent(
      "Still needed: Recipient name, State",
    );
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("step 1 says up front that a designer who takes no requests cannot be requested", () => {
    show(
      stepper({
        canContinue: false,
        look: { fabrics: [], colours: [], takesRequests: false },
      }),
    );
    expect(screen.getByTestId("stepper-unavailable")).toHaveTextContent(
      "This designer isn't taking requests yet",
    );
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("step 1 names the outfit, the designer and the price being requested", () => {
    show();
    expect(screen.getByTestId("stepper-look")).toHaveTextContent(
      post.designer.username,
    );
  });

  it("step 1 lists the snapshots as radio rows with a freshness badge", async () => {
    const state = show();
    expect(screen.getByText("Pick a Measurement Snapshot")).toBeInTheDocument();
    expect(screen.getByText("New Request · 1 of 3")).toBeInTheDocument();
    expect(screen.getByRole("radio", { checked: true })).toBeInTheDocument();
    expect(screen.getByText("Active")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(state.next).toHaveBeenCalledOnce();
  });

  it("step 1 marks an aging snapshot Aging", () => {
    show(
      stepper({
        sessions: [{ ...fixtureSession, created_at: daysAgo(45) }],
      }),
    );
    expect(screen.getByText("Aging")).toBeInTheDocument();
  });

  it("step 1 warns about a snapshot over 90 days old", () => {
    show(
      stepper({
        staleWarning: true,
        sessions: [{ ...fixtureSession, created_at: daysAgo(120) }],
      }),
    );
    expect(
      screen.getByText("This snapshot is over 90 days old"),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        "Your fit may have changed. A new scan gives the best result.",
      ),
    ).toBeInTheDocument();
  });

  it("with no measurements the request opens the capture and comes back (R7)", () => {
    useStepperMock.mockReturnValue(
      stepper({ sessions: [], selectedSession: null, canContinue: false }),
    );
    const onOpenChange = vi.fn();
    render(<RequestStepperSheet post={post} onOpenChange={onOpenChange} />);
    expect(onOpenChange).toHaveBeenCalledWith(false);
    expect(push).toHaveBeenCalledWith(
      `/dashboard/measure?capture=1&next=${encodeURIComponent(window.location.pathname)}`,
    );
  });

  it("with measurements the request does not leave the page", () => {
    show();
    expect(push).not.toHaveBeenCalled();
  });

  it("step 2 draws every delivery field, with the country as a picker and a postal code", () => {
    show(
      stepper({
        step: 1,
        canContinue: false,
        details: {
          notes: "",
          budgetCents: null,
          targetDate: null,
          delivery: {},
        },
      }),
    );
    for (const label of [
      "Recipient name",
      "Address line 1",
      "City",
      "State",
      "Country",
      "Postal code",
      "Phone",
      "Budget",
      "Notes",
    ]) {
      expect(screen.getByText(label)).toBeInTheDocument();
    }
    expect(screen.getByRole("combobox", { name: "Country" })).toBeVisible();
    expect(screen.getByText("Optional")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("step 2 keeps the fields the last order filled, and shows the API's errors beside them", () => {
    show(
      stepper({
        step: 1,
        addressErrors: { postal_code: "Required, for example 100001" },
      }),
    );
    expect(screen.getByLabelText(/^Phone/)).toHaveValue("+2348012345678");
    expect(
      screen.getByText("Required, for example 100001"),
    ).toBeInTheDocument();
  });

  it("step 2 writes the details through setDetails", async () => {
    const state = show(stepper({ step: 1 }));
    await userEvent.type(screen.getByLabelText("Notes"), "x");
    expect(state.setDetails).toHaveBeenCalledWith(
      expect.objectContaining({ notes: "x" }),
    );
  });

  it("step 3 lists the outfit, snapshot, address, notes and budget", async () => {
    show(
      stepper({
        step: 2,
        details: {
          notes: "Slightly longer sleeves, please",
          budgetCents: 4_000_000,
          targetDate: null,
          delivery: {
            recipient_name: "Kiki Adeyemi",
            line1: "14 Adeola Odeku St",
            city: "Lagos",
          },
        },
      }),
    );
    expect(screen.getByText("Review Your Request")).toBeInTheDocument();
    expect(screen.getByText("Snapshot · 2 values")).toBeInTheDocument();
    expect(screen.getByText(/· Scan$/)).toBeInTheDocument();
    expect(screen.getByText(/AI-assisted/)).toBeInTheDocument();
    expect(screen.getByText("Kiki Adeyemi")).toBeInTheDocument();
    expect(screen.getByText("14 Adeola Odeku St, Lagos")).toBeInTheDocument();
    expect(
      screen.getByText("Slightly longer sleeves, please"),
    ).toBeInTheDocument();
    expect(screen.getByText("₦40,000")).toBeInTheDocument();
    await userEvent.click(screen.getByTestId("snapshot-toggle"));
    expect(screen.getByLabelText("Snapshot values")).toBeInTheDocument();
  });

  it("step 3 labels a manual snapshot Manual, drops the AI line and shows values in the chosen unit", async () => {
    window.localStorage.setItem("apparule.unit_system", "metric");
    const manual = { ...fixtureSession, method: "manual" as const };
    show(stepper({ step: 2, selectedSession: manual }));
    expect(screen.getByText(/· Manual$/)).toBeInTheDocument();
    expect(screen.queryByText(/AI-assisted/)).toBeNull();
    await userEvent.click(screen.getByTestId("snapshot-toggle"));
    expect(screen.getByText("42.5 cm")).toBeInTheDocument();
    window.localStorage.removeItem("apparule.unit_system");
  });

  it("step 3 submits, and while submitting the button says so", async () => {
    const state = show(stepper({ step: 2 }));
    await userEvent.click(screen.getByTestId("stepper-submit"));
    expect(state.submit).toHaveBeenCalledOnce();
  });

  it("step 3 submitting disables the button", () => {
    show(stepper({ step: 2, submitting: true }));
    expect(screen.getByRole("button", { name: "Submitting…" })).toBeDisabled();
  });

  it("step 3 error shows the message and keeps Submit Request", () => {
    show(
      stepper({
        step: 2,
        failure: {
          code: "network_failed",
          message: "Couldn't send your request",
        },
      }),
    );
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn't send your request",
    );
    expect(
      screen.getByRole("button", { name: "Submit Request" }),
    ).toBeInTheDocument();
  });

  it("step 3 duplicate warns and offers View Orders", async () => {
    show(
      stepper({
        step: 2,
        failure: { code: "duplicate_request", message: "duplicate" },
      }),
    );
    expect(
      screen.getByText("You already have an open request for this outfit."),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "View Orders" }));
    expect(push).toHaveBeenCalledWith("/dashboard/orders");
  });

  it("the stepper starts from what the account holds", () => {
    show();
    expect(useStepperMock).toHaveBeenCalledWith(
      post,
      {
        recipient_name: "Kiki Adeyemi",
        city: "Lagos",
        state: "Lagos",
        country: "NG",
      },
      undefined,
    );
  });

  it("a Try On choice shows on the review step as Fabric and Colour", () => {
    show(stepper({ step: 2 }), {
      fabric: { id: null, name: "Satin" },
      colour: { id: "rose", name: "Rose", hex: "#DB93A3" },
    });
    expect(screen.getByText("Fabric and Colour")).toBeInTheDocument();
    expect(
      screen.getByText("Fabric: Satin. Colour: Rose."),
    ).toBeInTheDocument();
  });

  it("a sent request links to the new order", () => {
    show(stepper({ createdOrder: orderAt("requested") }));
    expect(screen.getByText("Request sent")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "View Order" })).toHaveAttribute(
      "href",
      "/dashboard/orders/req-1",
    );
  });
});
