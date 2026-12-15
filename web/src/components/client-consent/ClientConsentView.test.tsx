// The shop customer's page behind the consent link: what is asked, the age
// step and its rules, agree and decline, withdraw once agreed, and a plain
// notice for a link that is answered, expired or unknown.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { ClientConsentLink } from "@/models/entities/client-book";

const consentLink = vi.fn();
const decideConsent = vi.fn();
vi.mock("@/models/repositories/clients-repo", () => ({
  clientsRepo: {
    consentLink: (token: string) => consentLink(token),
    decideConsent: (token: string, input: unknown) =>
      decideConsent(token, input),
  },
}));

import { ClientConsentView } from "./ClientConsentView";

function link(state: ClientConsentLink["state"]): ClientConsentLink {
  const live = state === "open" || state === "granted";
  return {
    state,
    client_name: "Zainab Bello",
    designer: { username: "amara", display_name: "Amara Atelier" },
    measures: live ? ["bust", "waist", "shoulder_to_waist"] : [],
    purposes: live ? ["keep", "make", "copy"] : [],
    text_version: "1",
    expires_at: "2026-12-25T10:00:00Z",
    decided_at: state === "open" ? null : "2026-12-16T10:00:00Z",
    answered_by: state === "open" ? null : "self",
  };
}

beforeEach(() => {
  consentLink.mockReset();
  decideConsent.mockReset();
});

describe("ClientConsentView", () => {
  it("shows who asks, what for and which measurements before any choice", async () => {
    consentLink.mockResolvedValue(link("open"));
    render(<ClientConsentView token="t1" />);

    expect(
      await screen.findByRole("heading", {
        name: "Amara Atelier asks to keep your measurements",
      }),
    ).toBeInTheDocument();
    expect(consentLink).toHaveBeenCalledWith("t1");
    expect(
      screen.getByText("Use them to make and fit your garments."),
    ).toBeInTheDocument();
    const measures = screen.getByTestId("client-consent-measures");
    expect(measures).toHaveTextContent("Bust");
    expect(measures).toHaveTextContent("Shoulder to waist");
    expect(screen.getByTestId("consent-agree")).toBeDisabled();
    expect(screen.getByTestId("consent-decline")).toBeDisabled();
  });

  it("lets an adult agree for themselves and then withdraw", async () => {
    consentLink.mockResolvedValue(link("open"));
    decideConsent.mockResolvedValueOnce(link("granted"));
    decideConsent.mockResolvedValueOnce(link("withdrawn"));
    render(<ClientConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("radio", { name: /18 or older/ }),
    );
    await userEvent.click(screen.getByTestId("consent-agree"));
    expect(decideConsent).toHaveBeenCalledWith("t1", {
      decision: "agree",
      text_version: "1",
      age_band: "18_plus",
      answered_by: "self",
    });
    expect(
      await screen.findByRole("heading", { name: "You agreed" }),
    ).toBeInTheDocument();

    await userEvent.click(screen.getByTestId("consent-withdraw"));
    expect(decideConsent).toHaveBeenLastCalledWith("t1", {
      decision: "withdraw",
    });
    expect(
      await screen.findByRole("heading", { name: "You withdrew your consent" }),
    ).toBeInTheDocument();
  });

  it("asks a parent or guardian to answer for 13 to 17, and takes only a decline under 13", async () => {
    consentLink.mockResolvedValue(link("open"));
    decideConsent.mockResolvedValue(link("granted"));
    render(<ClientConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("radio", { name: /13 to 17/ }),
    );
    expect(screen.getByTestId("consent-agree")).toBeDisabled();
    await userEvent.click(
      screen.getByRole("checkbox", {
        name: "I am this customer’s parent or guardian",
      }),
    );
    await userEvent.click(screen.getByTestId("consent-agree"));
    expect(decideConsent).toHaveBeenCalledWith("t1", {
      decision: "agree",
      text_version: "1",
      age_band: "13_17",
      answered_by: "parent",
    });
  });

  it("offers only Decline under 13", async () => {
    consentLink.mockResolvedValue(link("open"));
    decideConsent.mockResolvedValue(link("declined"));
    render(<ClientConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("radio", { name: /Under 13/ }),
    );
    expect(screen.getByTestId("consent-agree")).toBeDisabled();
    await userEvent.click(screen.getByTestId("consent-decline"));
    expect(decideConsent).toHaveBeenCalledWith("t1", {
      decision: "decline",
      text_version: "1",
      age_band: "under_13",
      answered_by: "self",
    });
    expect(
      await screen.findByRole("heading", { name: "You declined" }),
    ).toBeInTheDocument();
  });

  it("tells the customer when the text changed and keeps the choice open", async () => {
    consentLink.mockResolvedValue(link("open"));
    decideConsent.mockRejectedValue(
      new ApiError("consent_text_changed", "changed", 409),
    );
    render(<ClientConsentView token="t1" />);
    await userEvent.click(
      await screen.findByRole("radio", { name: /18 or older/ }),
    );
    await userEvent.click(screen.getByTestId("consent-agree"));
    expect(
      await screen.findByText(
        "The text changed while you were reading. Reload the page and read it again.",
      ),
    ).toBeInTheDocument();
    expect(screen.getByTestId("consent-agree")).toBeEnabled();
  });

  it("says plainly when a link is expired, declined or not valid", async () => {
    consentLink.mockResolvedValueOnce(link("expired"));
    const view = render(<ClientConsentView token="t2" />);
    expect(
      await screen.findByRole("heading", {
        name: "This link is no longer active",
      }),
    ).toBeInTheDocument();
    view.unmount();

    consentLink.mockRejectedValueOnce(
      new ApiError("not_found", "Not found", 404),
    );
    render(<ClientConsentView token="t3" />);
    expect(
      await screen.findByRole("heading", { name: "This link is not valid" }),
    ).toBeInTheDocument();
  });

  it("lets the holder of a replaced link withdraw, with no client or designer details", async () => {
    const replaced: ClientConsentLink = {
      ...link("expired"),
      state: "replaced",
      client_name: "",
      designer: { username: "", display_name: "" },
      withdrawn_at: null,
    };
    consentLink.mockResolvedValue(replaced);
    decideConsent.mockResolvedValue({
      ...replaced,
      withdrawn_at: "2026-12-16T11:00:00Z",
    });
    render(<ClientConsentView token="t3" />);

    expect(
      await screen.findByRole("heading", {
        name: "This agreement was replaced by a newer one",
      }),
    ).toBeInTheDocument();
    expect(screen.queryByText(/Zainab|Amara/)).not.toBeInTheDocument();
    await userEvent.click(screen.getByTestId("consent-withdraw"));
    expect(decideConsent).toHaveBeenCalledWith("t3", { decision: "withdraw" });
    expect(
      await screen.findByRole("heading", {
        name: "You withdrew this agreement",
      }),
    ).toBeInTheDocument();
    expect(screen.queryByTestId("consent-withdraw")).not.toBeInTheDocument();
  });
});
