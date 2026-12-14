// Delete Account (B7): review, typed DELETE gate, loading and errors.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { DELETED, KEPT, KEPT_NOTE } from "@/lib/account-deletion";
import { ApiError } from "@/lib/api";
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
  it("says everything that is kept and links the full list", () => {
    render(<DeleteAccountPane />);
    expect(
      screen.getByRole("heading", { name: "What Is Kept" }),
    ).toBeInTheDocument();
    const note = screen.getByText(KEPT_NOTE).textContent ?? "";
    for (const [key, fact] of Object.entries(KEPT))
      expect(note, key).toContain(fact.short);
    for (const words of [
      "Orders, payments, payouts and sponsored post charges",
      "anonymous Deleted user",
      "messages stay until 30 days after it closes",
      "Reports others made about you stay as safety records",
      "their evidence for no more than 30 days from the report",
      "Server logs last up to 30 days",
    ])
      expect(note).toContain(words);
    expect(
      screen.getByRole("link", { name: "Read the Account Deletion Page" }),
    ).toHaveAttribute("href", "/delete-account#kept-heading");
  });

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

  it("leaves for sign-in even when the sign-out call fails", async () => {
    signOut.mockRejectedValue(new Error("offline"));
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    await userEvent.type(screen.getByLabelText("Confirmation"), "DELETE");
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    await waitFor(() => expect(replace).toHaveBeenCalledWith("/signin"));
    expect(
      screen.queryByText("Couldn't delete your account. Try again."),
    ).not.toBeInTheDocument();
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

  it("says why when open orders block the deletion, with a link to Orders", async () => {
    data = settingsData({
      requestDeletion: vi
        .fn()
        .mockRejectedValue(
          new ApiError("account_has_active_orders", "open orders", 409),
        ),
    });
    render(<DeleteAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    await userEvent.type(screen.getByLabelText("Confirmation"), "DELETE");
    await userEvent.click(
      screen.getByRole("button", { name: "Delete My Account" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Finish or cancel your open orders before deleting your account.",
    );
    expect(screen.getByRole("link", { name: "View Orders" })).toHaveAttribute(
      "href",
      "/dashboard/orders",
    );
    expect(
      screen.queryByText("Couldn't delete your account. Try again."),
    ).not.toBeInTheDocument();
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
