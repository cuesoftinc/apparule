// The web age step: the owner's copy, 18 or older in one tap, 13 to 17 with
// the parent's name and address (sent to the API) and the tick, under 13
// refused on the same screen with nothing stored, and the API's refusal of
// the account's own address shown on the field.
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
    setAgeBand: (band: string, parent?: { name: string; email: string }) =>
      setAgeBand(band, parent),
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

async function fillTeen(name = "Ngozi Adeyemi", email = "mum@example.com") {
  await userEvent.click(screen.getByRole("radio", { name: /I am 13 to 17/ }));
  await userEvent.type(screen.getByLabelText("Parent or Guardian Name"), name);
  await userEvent.type(
    screen.getByLabelText("Parent or Guardian Email"),
    email,
  );
  await userEvent.click(screen.getByRole("checkbox", { name: /I have asked/ }));
}

describe("AgeStep", () => {
  it("stacks one full-width Continue over Back, as the body step does", () => {
    render(<AgeStep />);
    const group = screen.getByRole("group");
    expect(group.className).toContain("flex-col");
    expect(
      screen.getByRole("button", { name: "Continue" }).className,
    ).toContain("w-full");
    expect(group.lastElementChild).toHaveTextContent("Back");
  });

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

  it("offers three choices, the third for under 13", () => {
    render(<AgeStep />);
    expect(screen.getAllByRole("radio").map((r) => r.textContent)).toEqual([
      "I am 18 or olderYou agree to the terms for yourself.",
      "I am 13 to 17A parent or guardian must agree before you can use Apparule.",
      "I am under 13Apparule is for people 13 and over.",
    ]);
  });

  it("18 or older records the band with no address", async () => {
    render(<AgeStep />);
    await userEvent.click(
      screen.getByRole("radio", { name: /I am 18 or older/ }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));

    expect(setAgeBand).toHaveBeenCalledWith("18_plus", undefined);
    expect(screen.queryByLabelText("Parent or Guardian Name")).toBeNull();
    expect(refreshAccount).toHaveBeenCalled();
  });

  it("an adult answer owes the body step; a teen answer does not", async () => {
    setAgeBand.mockResolvedValue({ id: "acc-1", age_band: "18_plus" });
    const view = render(<AgeStep />);
    await userEvent.click(
      screen.getByRole("radio", { name: /I am 18 or older/ }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(window.sessionStorage.getItem("apparule.body-step")).toBe("acc-1");
    view.unmount();

    window.sessionStorage.clear();
    setAgeBand.mockResolvedValue({ id: "acc-2", age_band: "13_17" });
    render(<AgeStep />);
    await fillTeen();
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );
    expect(window.sessionStorage.getItem("apparule.body-step")).toBeNull();
  });

  it("13 to 17 needs the name, the address and the tick, then sends both", async () => {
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
    await userEvent.click(
      screen.getByRole("checkbox", {
        name: "I have asked my parent or guardian",
      }),
    );
    expect(send).toBeDisabled();
    await userEvent.type(
      screen.getByLabelText("Parent or Guardian Name"),
      "  Ngozi Adeyemi ",
    );
    await userEvent.click(send);

    expect(setAgeBand).toHaveBeenCalledWith("13_17", {
      name: "Ngozi Adeyemi",
      email: "mum@example.com",
    });
  });

  it("a name that is too short or has odd characters is caught before any request", async () => {
    render(<AgeStep />);
    await fillTeen("N");
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );
    expect(
      screen.getByText(
        "Enter your parent or guardian's name (2 to 80 characters).",
      ),
    ).toBeInTheDocument();

    await userEvent.clear(screen.getByLabelText("Parent or Guardian Name"));
    await userEvent.type(
      screen.getByLabelText("Parent or Guardian Name"),
      "Ngozi <b>",
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );
    expect(
      screen.getByText(
        "Use letters, spaces, apostrophes and hyphens in your parent or guardian's name.",
      ),
    ).toBeInTheDocument();
    expect(setAgeBand).not.toHaveBeenCalled();
  });

  it("a malformed address is caught before any request", async () => {
    render(<AgeStep />);
    await fillTeen("Ngozi Adeyemi", "mum");
    await userEvent.click(
      screen.getByRole("button", { name: "Send Consent Request" }),
    );

    expect(
      screen.getByText("Enter a valid email address."),
    ).toBeInTheDocument();
    expect(setAgeBand).not.toHaveBeenCalled();
  });

  it("under 13 is refused on the same screen, with nothing stored or refreshed", async () => {
    setAgeBand.mockRejectedValue(
      new ApiError("under_13", "Apparule is for people 13 and over", 422),
    );
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("radio", { name: /I am under 13/ }));
    expect(screen.queryByLabelText("Parent or Guardian Name")).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));

    expect(setAgeBand).toHaveBeenCalledWith("under_13", undefined);
    expect(
      await screen.findByRole("heading", {
        name: "Apparule Is for 13 and Over",
      }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("age-step-refused")).toBeInTheDocument();
    expect(screen.queryByRole("radio")).toBeNull();
    expect(refreshAccount).not.toHaveBeenCalled();
    expect(window.sessionStorage.length).toBe(0);
    expect(window.localStorage.length).toBe(0);
  });

  it("after the refusal Sign Out leaves and Back returns to the choices", async () => {
    setAgeBand.mockRejectedValue(new ApiError("under_13", "no", 422));
    render(<AgeStep />);
    await userEvent.click(screen.getByRole("radio", { name: /I am under 13/ }));
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    await screen.findByTestId("age-step-refused");

    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(screen.getAllByRole("radio")).toHaveLength(3);
    expect(
      screen.getByRole("radio", { name: /I am under 13/ }),
    ).toHaveAttribute("aria-checked", "false");

    await userEvent.click(screen.getByRole("radio", { name: /I am under 13/ }));
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    await userEvent.click(
      await screen.findByRole("button", { name: "Sign Out" }),
    );
    expect(signOut).toHaveBeenCalled();
    await vi.waitFor(() => expect(replace).toHaveBeenCalledWith("/signin"));
  });

  it("the account's own address is refused on the field", async () => {
    setAgeBand.mockRejectedValue(new ApiError("parent_email_own", "own", 422));
    render(<AgeStep />);
    await fillTeen("Ngozi Adeyemi", "me@example.com");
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
