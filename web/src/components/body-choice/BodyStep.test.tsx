// The body step (R118): the owner's question, three choices with a silhouette
// each, Continue saved to the account, Skip recorded with no body chosen.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { baseAccount } from "@/components/dashboard/settings/settings-test-utils";

const updateMe = vi.fn();
const replaceAccount = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { updateMe: (patch: unknown) => updateMe(patch) },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    account: baseAccount({ id: "acc-kiki", body_choice: "neutral" }),
    replaceAccount,
  }),
}));

import { BodyStep } from "./BodyStep";
import { markBodyStepPending } from "@/lib/body-step";

beforeEach(() => {
  updateMe.mockReset().mockResolvedValue(baseAccount({ body_choice: "men" }));
  replaceAccount.mockReset();
  window.sessionStorage.clear();
  markBodyStepPending("acc-kiki");
});

describe("BodyStep", () => {
  it("asks which body to show, with Woman, Man and Unisex", () => {
    render(<BodyStep />);
    expect(
      screen.getByRole("heading", { name: "Which Body Should We Show You?" }),
    ).toBeInTheDocument();
    for (const name of ["Woman", "Man", "Unisex"]) {
      expect(
        screen.getByRole("radio", { name: new RegExp(name) }),
      ).toBeVisible();
    }
    for (const body of ["women", "men", "neutral"]) {
      expect(screen.getByTestId(`silhouette-${body}`)).toBeInTheDocument();
    }
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("saves the chosen body on the account and ends the step", async () => {
    render(<BodyStep />);
    await userEvent.click(screen.getByRole("radio", { name: /Man/ }));
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    await waitFor(() =>
      expect(updateMe).toHaveBeenCalledWith({ body_choice: "men" }),
    );
    expect(replaceAccount).toHaveBeenCalledWith(
      expect.objectContaining({ body_choice: "men" }),
    );
    expect(window.sessionStorage.getItem("apparule.body-step")).toBeNull();
  });

  it("Skip records the skip and chooses no body, so the first portrait asks", async () => {
    render(<BodyStep />);
    await userEvent.click(screen.getByRole("button", { name: "Skip" }));
    await waitFor(() =>
      expect(updateMe).toHaveBeenCalledWith({ body_step_skipped: true }),
    );
    expect(updateMe).toHaveBeenCalledTimes(1);
    expect(window.sessionStorage.getItem("apparule.body-step")).toBeNull();
  });

  it("still ends the step when the save fails", async () => {
    updateMe.mockRejectedValue(new Error("down"));
    render(<BodyStep />);
    await userEvent.click(screen.getByRole("radio", { name: /Woman/ }));
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    await waitFor(() =>
      expect(window.sessionStorage.getItem("apparule.body-step")).toBeNull(),
    );
    expect(replaceAccount).not.toHaveBeenCalled();
  });
});
