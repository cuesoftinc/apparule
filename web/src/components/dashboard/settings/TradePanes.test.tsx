// Press and buyer panes: the role off turns on with Save, and an account that cannot hold the role gets a state instead of a form.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { baseAccount, push } from "./settings-test-utils";

let account = baseAccount({ age_band: "18_plus" });
const buyer = { state: { status: "ready" }, profile: null, reload: vi.fn() };
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("@/controllers/use-trade", () => ({
  useBuyer: () => ({ ...buyer, busy: false, failure: null }),
  usePress: () => ({ ...buyer, passes: [], busy: false, failure: null }),
}));

import { BuyerPane } from "./BuyerPane";
import { PressPane } from "./PressPane";

beforeEach(() => {
  account = baseAccount({ age_band: "18_plus" });
});

describe("press and buyer panes", () => {
  it("says the role is off and names Save as turning it on", () => {
    render(<BuyerPane />);
    expect(screen.getByTestId("role-off")).toHaveTextContent(
      "Buyer Account is off. Saving these details turns it on.",
    );
    expect(
      screen.getByRole("button", { name: "Turn On Buyer Account" }),
    ).toBeInTheDocument();
  });

  it("shows no form to an account under 18", () => {
    account = baseAccount({ age_band: "13_17" });
    render(<PressPane />);
    expect(
      screen.getByText("Press accounts are for people aged 18 and over"),
    ).toBeInTheDocument();
    expect(screen.queryByRole("textbox")).toBeNull();
  });

  it("shows the quiet state where the deployment runs no press and buyer accounts", () => {
    render(
      <CapabilitiesProvider
        initial={{ ...ALL_CAPABILITIES, press_buyers: false }}
      >
        <BuyerPane />
      </CapabilitiesProvider>,
    );
    expect(screen.queryByRole("textbox")).toBeNull();
    expect(screen.getByRole("status")).toBeInTheDocument();
  });
});
