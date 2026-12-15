// Become a Designer pane (B8): form, error, submitted and loading states.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { baseAccount, push, showToast } from "./settings-test-utils";

const enable = vi.fn();
const refreshAccount = vi.fn();
let account = baseAccount();
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: {
    enable: (...a: unknown[]) => enable(...a),
    banks: vi.fn(),
  },
}));
const updateMe = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { updateMe: (...a: unknown[]) => updateMe(...a) },
}));
vi.mock("@/controllers/use-countries", () => ({
  useCountries: () => [{ code: "NG", name: "Nigeria", currency: "NGN" }],
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account, refreshAccount }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));

import { BecomeDesignerPane } from "./BecomeDesignerPane";
import { PayoutAccountPane } from "./PayoutAccountPane";

async function fillForm() {
  await userEvent.type(screen.getByLabelText("Brand Name"), "Atelier Zainab");
  await userEvent.type(screen.getByLabelText("Location"), "Abuja, Nigeria");
  await userEvent.type(
    screen.getByLabelText("Instagram or Website"),
    "@atelierzainab",
  );
}

beforeEach(() => {
  enable.mockReset();
  updateMe.mockReset();
  refreshAccount.mockReset();
  push.mockReset();
  account = baseAccount();
});

describe("BecomeDesignerPane", () => {
  it.each([
    ["Become a Designer", BecomeDesignerPane],
    ["Payout Account", PayoutAccountPane],
  ])("tells a 13 to 17 account why, with no form: %s", (_name, Pane) => {
    account = { ...baseAccount(), age_band: "13_17" };
    render(<Pane />);
    expect(
      screen.getByText("Designer accounts are for people aged 18 and over"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Back to Settings" }),
    ).toHaveAttribute("href", "/dashboard/settings");
    expect(screen.queryByLabelText("Brand Name")).toBeNull();
    expect(
      screen.queryByRole("button", { name: /submit|continue|save/i }),
    ).toBeNull();
    expect(enable).not.toHaveBeenCalled();
  });

  it("ticks the terms from the words and links the terms", async () => {
    render(<BecomeDesignerPane />);
    await userEvent.click(screen.getByText("I agree to the Designer terms"));
    expect(
      screen.getByRole("checkbox", { name: "I agree to the Designer terms" }),
    ).toHaveAttribute("aria-checked", "true");
    expect(
      screen.getByRole("link", { name: "Read the Designer terms" }),
    ).toHaveAttribute("href", "https://terms.cuesoft.io/apparule/");
  });

  it("carries the country typed here to the profile location payouts read", async () => {
    enable.mockResolvedValue({ id: "des-1" });
    updateMe.mockResolvedValue({});
    account = baseAccount({ profile_location: null });
    render(<BecomeDesignerPane />);
    await fillForm();
    await userEvent.click(screen.getByText("I agree to the Designer terms"));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Application" }),
    );
    await screen.findByText("Welcome, designer");
    expect(updateMe).toHaveBeenCalledWith({
      profile_location: { city: "Abuja", state: "Abuja", country: "NG" },
    });
  });

  it("keeps Submit Application off until there is a name and the terms are agreed", async () => {
    render(<BecomeDesignerPane />);
    const submit = screen.getByRole("button", { name: "Submit Application" });
    expect(submit).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Brand Name"), "Atelier Zainab");
    expect(submit).toBeDisabled();
    await userEvent.click(
      screen.getByRole("checkbox", { name: "I agree to the Designer terms" }),
    );
    expect(submit).toBeEnabled();
  });

  it("sends the application and welcomes the new designer with next steps", async () => {
    enable.mockResolvedValue({ id: "des-1" });
    render(<BecomeDesignerPane />);
    await fillForm();
    await userEvent.click(
      screen.getByRole("checkbox", { name: "I agree to the Designer terms" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Application" }),
    );
    expect(enable).toHaveBeenCalledWith(
      "Atelier Zainab",
      "Abuja, Nigeria · @atelierzainab",
    );
    expect(await screen.findByText("Welcome, designer")).toBeInTheDocument();
    expect(refreshAccount).toHaveBeenCalled();
    await userEvent.click(
      screen.getByRole("button", { name: "Add Payout Account" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/settings/payout");
    expect(screen.getByRole("button", { name: "Post a Look" })).toBeEnabled();
  });

  it("shows the error with the form kept and Try Again", async () => {
    enable.mockRejectedValueOnce(new Error("offline"));
    render(<BecomeDesignerPane />);
    await fillForm();
    await userEvent.click(
      screen.getByRole("checkbox", { name: "I agree to the Designer terms" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Application" }),
    );
    expect(await screen.findByTestId("application-error")).toHaveTextContent(
      "Couldn't send your application",
    );
    expect(screen.getByLabelText("Brand Name")).toHaveValue("Atelier Zainab");
    enable.mockResolvedValueOnce({ id: "des-1" });
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByText("Welcome, designer")).toBeInTheDocument();
  });

  it("tells an existing designer the profile is active", () => {
    account = baseAccount({ designer: { enabled: true, kyc_complete: false } });
    render(<BecomeDesignerPane />);
    expect(
      screen.getByText(
        "Your designer profile is active. Add a payout account to accept requests.",
      ),
    ).toBeInTheDocument();
    expect(screen.getByText("Designer profile active")).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: "Designer Profile" }),
    ).toBeInTheDocument();
    expect(screen.queryByText("Welcome, designer")).toBeNull();
  });

  it("asks no payout account of a designer the API never pays", () => {
    account = baseAccount({
      designer: {
        enabled: true,
        kyc_complete: false,
        payouts_available: false,
      },
    });
    render(<BecomeDesignerPane />);
    expect(screen.getByText("Designer profile active")).toBeInTheDocument();
    expect(
      screen.getByText(
        "Payouts aren't available on this account, so its looks don't take requests.",
      ),
    ).toBeInTheDocument();
    expect(screen.queryByText("Welcome, designer")).toBeNull();
    expect(screen.queryByText(/payout account/)).toBeNull();
  });
});
