// Settings > Body (R118): the choice the body step asks, changeable here.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  baseAccount,
  push,
  settingsData,
  showToast,
} from "./settings-test-utils";

let data = settingsData();
vi.mock("./settings-context", () => ({ useSettingsData: () => data }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));

import { BodyPane } from "./BodyPane";

beforeEach(() => {
  data = settingsData();
  showToast.mockReset();
});

describe("BodyPane", () => {
  it("shows the account's body as the selected one", () => {
    data = settingsData({
      account: baseAccount({
        body_choice: "men",
        measurement_template: "women",
      }),
    });
    render(<BodyPane />);
    expect(screen.getByRole("radio", { name: /Man/ })).toHaveAttribute(
      "aria-checked",
      "true",
    );
    expect(screen.getByRole("radio", { name: /Woman/ })).toHaveAttribute(
      "aria-checked",
      "false",
    );
  });

  it("reads the template's body for an account that never chose", () => {
    data = settingsData({
      account: baseAccount({ measurement_template: "women" }),
    });
    render(<BodyPane />);
    expect(screen.getByRole("radio", { name: /Woman/ })).toHaveAttribute(
      "aria-checked",
      "true",
    );
  });

  it("saves a new choice on the account", async () => {
    render(<BodyPane />);
    await userEvent.click(screen.getByRole("radio", { name: /Unisex Body/ }));
    await waitFor(() =>
      expect(data.updateAccount).toHaveBeenCalledWith({
        body_choice: "neutral",
      }),
    );
    expect(showToast).toHaveBeenCalledWith({
      kind: "success",
      message: "Body saved",
    });
  });

  it("saves nothing for the body already chosen", async () => {
    data = settingsData({ account: baseAccount({ body_choice: "men" }) });
    render(<BodyPane />);
    await userEvent.click(screen.getByRole("radio", { name: /Man/ }));
    expect(data.updateAccount).not.toHaveBeenCalled();
  });

  it("says so when the save fails", async () => {
    data = settingsData({
      updateAccount: vi.fn().mockRejectedValue(new Error("down")),
    });
    render(<BodyPane />);
    await userEvent.click(screen.getByRole("radio", { name: /Unisex Body/ }));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn't save your body",
      }),
    );
  });

  it("offers a retry when the account cannot be read", async () => {
    data = settingsData({ account: null, error: new Error("x") });
    render(<BodyPane />);
    await userEvent.click(
      screen.getByRole("button", { name: /retry|try again/i }),
    );
    expect(data.reload).toHaveBeenCalled();
  });
});
