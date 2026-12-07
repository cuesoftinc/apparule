// Delete Account (B7): review, typed DELETE gate, loading and errors.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { DELETED, KEPT_NOTE } from "@/lib/account-deletion";
import { push, replace, settingsData } from "./settings-test-utils";

let data = settingsData();
const signOut = vi.fn();
vi.mock("./settings-context", () => ({ useSettingsData: () => data }));
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => ({ signOut }) }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace, back: vi.fn() }),
}));

import { DeleteAccountPane } from "./DeleteAccountPane";

beforeEach(() => {
  data = settingsData();
  push.mockReset();
  replace.mockReset();
  signOut.mockReset();
  signOut.mockResolvedValue(undefined);
});

describe("DeleteAccountPane", () => {
  it("lists what gets deleted with both buttons", () => {
    render(<DeleteAccountPane />);
    expect(screen.getByText("What Gets Deleted")).toBeInTheDocument();
    for (const row of Object.values(DELETED)) {
      expect(screen.getByText(row.title)).toBeInTheDocument();
      expect(screen.getByText(row.short)).toBeInTheDocument();
    }
    expect(screen.getAllByRole("listitem")).toHaveLength(
      Object.keys(DELETED).length,
    );
    expect(screen.getByText(KEPT_NOTE)).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Delete My Account" }),
    ).toBeEnabled();
    expect(
      screen.getByRole("button", { name: "Keep My Account" }),
    ).toBeEnabled();
  });

  it("Keep My Account returns to Account and Data", async () => {
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Keep My Account" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/settings/account");
  });

  it("loading shows skeleton rows and a disabled Delete My Account", () => {
    data = settingsData({ loading: true, account: null });
    render(<DeleteAccountPane />);
    expect(screen.getByRole("status", { name: "Loading" })).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Delete My Account" }),
    ).toBeDisabled();
  });

  it("an error keeps only Try Again and Keep My Account", async () => {
    data = settingsData({ error: "boom", account: null });
    render(<DeleteAccountPane />);
    expect(screen.getByText("Couldn't load your account")).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Delete My Account" }),
    ).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(data.reload).toHaveBeenCalled();
  });

  it("the confirm step arms only on the exact word DELETE", async () => {
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    expect(
      screen.getByText(/Type DELETE below to confirm/),
    ).toBeInTheDocument();
    const confirm = screen.getByRole("button", { name: "Delete My Account" });
    expect(confirm).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Confirmation"), "delete");
    expect(confirm).toBeDisabled();
    await userEvent.clear(screen.getByLabelText("Confirmation"));
    await userEvent.type(screen.getByLabelText("Confirmation"), "DELETE");
    expect(confirm).toBeEnabled();
  });

  it("deletes, signs out and leaves for sign-in", async () => {
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    await userEvent.type(screen.getByLabelText("Confirmation"), "DELETE");
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    await waitFor(() => expect(replace).toHaveBeenCalledWith("/signin"));
    expect(data.requestDeletion).toHaveBeenCalledTimes(1);
    expect(signOut).toHaveBeenCalledTimes(1);
  });

  it("shows the failure on the field and stays signed in", async () => {
    data = settingsData({
      requestDeletion: vi.fn().mockRejectedValue(new Error("boom")),
    });
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    await userEvent.type(screen.getByLabelText("Confirmation"), "DELETE");
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    expect(
      await screen.findByText("Couldn't delete your account. Try again."),
    ).toBeInTheDocument();
    expect(signOut).not.toHaveBeenCalled();
    expect(
      screen.getByRole("button", { name: "Delete My Account" }),
    ).toBeEnabled();
  });

  it("shows the deleting state", async () => {
    data = settingsData({ deleting: true });
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    expect(screen.getByText("Deleting your account")).toBeInTheDocument();
    expect(screen.getByLabelText("Confirmation")).toBeDisabled();
  });
});
