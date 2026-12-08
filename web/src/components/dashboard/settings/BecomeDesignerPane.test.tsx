// Become a Designer pane (B8): form, error, submitted and loading states.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { baseAccount, push } from "./settings-test-utils";

const enable = vi.fn();
const refreshAccount = vi.fn();
let account = baseAccount();
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: { enable: (...a: unknown[]) => enable(...a) },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account, refreshAccount }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));

import { BecomeDesignerPane } from "./BecomeDesignerPane";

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
  refreshAccount.mockReset();
  push.mockReset();
  account = baseAccount();
});

describe("BecomeDesignerPane", () => {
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

  it("sends the application and shows Application sent", async () => {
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
    expect(await screen.findByText("Application sent")).toBeInTheDocument();
    expect(refreshAccount).toHaveBeenCalled();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to Settings" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/settings");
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
    expect(await screen.findByText("Application sent")).toBeInTheDocument();
  });

  it("shows the loading skeleton while the application goes out", async () => {
    enable.mockReturnValue(new Promise(() => {}));
    render(<BecomeDesignerPane />);
    await fillForm();
    await userEvent.click(
      screen.getByRole("checkbox", { name: "I agree to the Designer terms" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Application" }),
    );
    expect(
      screen.getAllByRole("status", { name: "Loading" }).length,
    ).toBeGreaterThan(0);
    expect(screen.queryByLabelText("Brand Name")).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Loading" })).toBeDisabled();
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
    expect(screen.queryByText("Application sent")).toBeNull();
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
    expect(screen.queryByText("Application sent")).toBeNull();
    expect(screen.queryByText(/payout account/)).toBeNull();
  });
});
