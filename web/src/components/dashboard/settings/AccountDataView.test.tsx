// B7 Account & data — danger ladder (Decided 2026-07-22): quiet-danger row
// rung; armed confirm = typed DELETE gate + export-first escape + Cancel;
// filled destructive only inside the armed sheet.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";

const requestDeletion = vi.fn();
const reload = vi.fn();
const useSettingsMock = vi.fn();
vi.mock("@/controllers/use-settings", () => ({
  useSettings: (...a: unknown[]) => useSettingsMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
}));

import { AccountDataView } from "./AccountDataView";
import { ToastProvider } from "../toast-context";

beforeEach(() => {
  requestDeletion.mockReset().mockResolvedValue({});
  reload.mockReset();
  useSettingsMock.mockReturnValue({
    account: { deletion_state: "active" },
    loading: false,
    error: null,
    exporting: false,
    deleting: false,
    exportData: vi.fn().mockResolvedValue("blob:mock"),
    requestDeletion,
    reload,
  });
});

function renderView() {
  return render(
    <ToastProvider>
      <AccountDataView />
    </ToastProvider>,
  );
}

describe("AccountDataView loading", () => {
  it("shows a loading skeleton and hides export/delete while settings load", () => {
    useSettingsMock.mockReturnValue({
      account: null,
      loading: true,
      exporting: false,
      deleting: false,
      exportData: vi.fn(),
      requestDeletion,
    });
    renderView();
    expect(document.querySelector('[aria-busy="true"]')).not.toBeNull();
    expect(screen.queryByTestId("export-data")).not.toBeInTheDocument();
    expect(screen.queryByTestId("delete-all")).not.toBeInTheDocument();
  });

  it("renders export/delete once settings finish loading", () => {
    renderView();
    expect(document.querySelector('[aria-busy="true"]')).toBeNull();
    expect(screen.getByTestId("export-data")).toBeInTheDocument();
    expect(screen.getByTestId("delete-all")).toBeInTheDocument();
  });

  it("shows an error with retry when settings fail to load, and hides export/delete", async () => {
    useSettingsMock.mockReturnValue({
      account: null,
      loading: false,
      error: "Failed to load settings",
      exporting: false,
      deleting: false,
      exportData: vi.fn(),
      requestDeletion,
      reload,
    });
    renderView();
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Account & data couldn't load.",
    );
    expect(screen.queryByTestId("export-data")).not.toBeInTheDocument();
    expect(screen.queryByTestId("delete-all")).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Retry" }));
    expect(reload).toHaveBeenCalledOnce();
  });
});

describe("AccountDataView danger ladder", () => {
  it("row rung renders quiet-danger; filled destructive only in the armed sheet", async () => {
    renderView();
    const row = screen.getByTestId("delete-all");
    expect(row).toHaveAttribute("data-kind", "quiet-danger");
    await userEvent.click(row);
    expect(screen.getByTestId("confirm-delete-all")).toHaveAttribute(
      "data-kind",
      "destructive",
    );
  });

  it("typed DELETE arms the confirm; the export-first escape hatch is present", async () => {
    renderView();
    await userEvent.click(screen.getByTestId("delete-all"));

    const confirm = screen.getByTestId("confirm-delete-all");
    expect(confirm).toBeDisabled();
    expect(screen.getByTestId("export-first")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Cancel" })).toBeInTheDocument();

    await userEvent.type(screen.getByTestId("delete-confirm-input"), "delete");
    expect(confirm).toBeDisabled(); // exact token

    await userEvent.clear(screen.getByTestId("delete-confirm-input"));
    await userEvent.type(screen.getByTestId("delete-confirm-input"), "DELETE");
    expect(confirm).toBeEnabled();
    await userEvent.click(confirm);
    expect(requestDeletion).toHaveBeenCalledOnce();
  });

  it("closing the sheet disarms the typed token", async () => {
    renderView();
    await userEvent.click(screen.getByTestId("delete-all"));
    await userEvent.type(screen.getByTestId("delete-confirm-input"), "DELETE");
    await userEvent.click(screen.getByRole("button", { name: "Cancel" }));
    // re-open: the gate must be armed again from scratch
    await userEvent.click(screen.getByTestId("delete-all"));
    expect(screen.getByTestId("delete-confirm-input")).toHaveValue("");
    expect(screen.getByTestId("confirm-delete-all")).toBeDisabled();
  });
});

describe("AccountDataView deletion refusals", () => {
  it.each([
    ["apple_revoke_failed", 503, /disconnect your Apple ID/],
    ["account_has_active_orders", 409, /open orders/],
  ])("says what to do when the API answers %s", async (code, status, text) => {
    requestDeletion.mockRejectedValue(new ApiError(code, "x", status));
    renderView();
    await userEvent.click(screen.getByTestId("delete-all"));
    await userEvent.type(screen.getByTestId("delete-confirm-input"), "DELETE");
    await userEvent.click(screen.getByTestId("confirm-delete-all"));
    expect(await screen.findByText(text)).toBeInTheDocument();
  });
});
