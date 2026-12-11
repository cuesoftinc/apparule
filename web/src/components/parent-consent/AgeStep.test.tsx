// The web age step: the owner's copy, 18 or older in one tap, 13 to 17 with
// the parent's address (sent to the API) and the tick, and the API's refusal
// of the account's own address shown on the field.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";

const setAgeBand = vi.fn();
const refreshAccount = vi.fn();
const signOut = vi.fn();
const replace = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: {
    setAgeBand: (band: string, email?: string) => setAgeBand(band, email),
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ refreshAccount, signOut }),
}));
vi.mock("next/navigation", () => ({ useRouter: () => ({ replace }) }));

import { AgeStep } from "./AgeStep";

beforeEach(() => {
  setAgeBand.mockReset().mockResolvedValue({});
  refreshAccount.mockReset().mockResolvedValue(undefined);
  signOut.mockReset().mockResolvedValue(undefined);
  replace.mockReset();
  window.sessionStorage.clear();
});

describe("AgeStep", () => {
  it("shows the age step copy word for word", () => {
    render(<AgeStep />);
    expect(screen.getByText("Your Age")).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: "How Old Are You?" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        "Apparule is for people 13 and over. Under 18s need a parent or guardian to agree.",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByText("You agree to the terms for yourself."),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        "A parent or guardian must agree before you can use Apparule.",
      ),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("18 or older records the band with no address", async () => {
    render(<AgeStep />);
    await userEvent.click(
      screen.getByRole("radio", { name: /I am 18 or older/ }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));

    expect(setAgeBand).toHaveBeenCalledWith("18_plus", undefined);
    expect(refreshAccount).toHaveBeenCalled();
  });

  it("an adult answer owes the body step; a teen answer does not", async () => {
    setAgeBand.mockResolvedValue({ id: "acc-1", age_band: "18_plus" });
    const adult = render(<AgeStep />);
    await userEvent.click(
      screen.getByRole("radio", { name: /I am 18 or older/ }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(window.sessionStorage.getItem("apparule.body-step")).toBe("acc-1");
    adult.unmount();

    window.sessionStorage.clear();
    setAgeBand.mockResolvedValue({ id: "acc-2", age_band: "13_17" });
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("radio", { name: /I am 13 to 17/ }));
    await userEvent.type(
      screen.getByLabelText("Parent or Guardian Email"),
      "mum@example.com",
    );
    await userEvent.click(
      screen.getByRole("checkbox", { name: /I have asked/ }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );
    expect(window.sessionStorage.getItem("apparule.body-step")).toBeNull();
  });

  it("13 to 17 needs the address and the tick, then sends the address", async () => {
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("radio", { name: /I am 13 to 17/ }));
    const send = screen.getByRole("button", { name: "Send Consent Request" });
    expect(send).toBeDisabled();
    expect(
      screen.getByText("We will email them a link to approve you."),
    ).toBeInTheDocument();

    await userEvent.type(
      screen.getByLabelText("Parent or Guardian Email"),
      "mum@example.com",
    );
    expect(send).toBeDisabled();
    await userEvent.click(
      screen.getByRole("checkbox", {
        name: "I have asked my parent or guardian",
      }),
    );
    await userEvent.click(send);

    expect(setAgeBand).toHaveBeenCalledWith("13_17", "mum@example.com");
  });

  it("a malformed address is caught before any request", async () => {
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("radio", { name: /I am 13 to 17/ }));
    await userEvent.type(
      screen.getByLabelText("Parent or Guardian Email"),
      "mum",
    );
    await userEvent.click(
      screen.getByRole("checkbox", { name: /I have asked/ }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );

    expect(
      screen.getByText("Enter a valid email address."),
    ).toBeInTheDocument();
    expect(setAgeBand).not.toHaveBeenCalled();
  });

  it("the account's own address is refused on the field", async () => {
    setAgeBand.mockRejectedValue(new ApiError("parent_email_own", "own", 422));
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("radio", { name: /I am 13 to 17/ }));
    await userEvent.type(
      screen.getByLabelText("Parent or Guardian Email"),
      "me@example.com",
    );
    await userEvent.click(
      screen.getByRole("checkbox", { name: /I have asked/ }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );

    expect(
      await screen.findByText(
        "Use your parent or guardian's email, not your own.",
      ),
    ).toBeInTheDocument();
    expect(refreshAccount).not.toHaveBeenCalled();
  });

  it("Back signs out to the sign-in screen", async () => {
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(signOut).toHaveBeenCalled();
    await vi.waitFor(() => expect(replace).toHaveBeenCalledWith("/signin"));
  });
});
