// The parent or guardian's page: names who asked and what approving allows,
// answers once, and says plainly when a link is used, expired, replaced, not
// valid or opened by the child's own session.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { ParentConsentLink } from "@/models";

const parentConsentLink = vi.fn();
const decideParentConsent = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: {
    parentConsentLink: (token: string) => parentConsentLink(token),
    decideParentConsent: (token: string, d: string) =>
      decideParentConsent(token, d),
  },
}));

import { ParentConsentFromLink, ParentConsentView } from "./ParentConsentView";

function link(state: ParentConsentLink["state"]): ParentConsentLink {
  return {
    state,
    child: { display_name: "Tobi Adeyemi", username: "tobi.makes" },
    expires_at: "2026-12-14T10:00:00Z",
    decided_at: null,
    allows: ["Post looks, stories and comments", "Message other people"],
    product: { name: "Apparule", maker: "Cuesoft" },
  };
}

beforeEach(() => {
  parentConsentLink.mockReset();
  decideParentConsent.mockReset();
});

describe("ParentConsentView", () => {
  it("names Apparule, who asked and what approving allows", async () => {
    parentConsentLink.mockResolvedValue(link("pending"));
    render(<ParentConsentView token="t1" />);

    expect(
      await screen.findByRole("heading", {
        name: "Tobi Adeyemi asked to use Apparule",
      }),
    ).toBeInTheDocument();
    expect(parentConsentLink).toHaveBeenCalledWith("t1");
    expect(
      screen.getByText(/Tobi Adeyemi \(@tobi\.makes\) is 13 to 17/),
    ).toBeInTheDocument();
    expect(
      screen.getByText("The Fashion Social App by Cuesoft"),
    ).toBeInTheDocument();
    expect(screen.getByText("Message other people")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Approve" })).toBeEnabled();
    expect(screen.getByRole("button", { name: "Decline" })).toBeEnabled();
  });

  it("approves once and then shows the answer with no buttons", async () => {
    parentConsentLink.mockResolvedValue(link("pending"));
    decideParentConsent.mockResolvedValue(link("approved"));
    render(<ParentConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("button", { name: "Approve" }),
    );

    expect(decideParentConsent).toHaveBeenCalledWith("t1", "approve");
    expect(
      await screen.findByRole("heading", {
        name: "You approved Tobi Adeyemi's account",
      }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Approve" })).toBeNull();
  });

  it("declines", async () => {
    parentConsentLink.mockResolvedValue(link("pending"));
    decideParentConsent.mockResolvedValue(link("declined"));
    render(<ParentConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("button", { name: "Decline" }),
    );

    expect(decideParentConsent).toHaveBeenCalledWith("t1", "decline");
    expect(
      await screen.findByRole("heading", {
        name: "You declined Tobi Adeyemi's account",
      }),
    ).toBeInTheDocument();
  });

  it("a link answered elsewhere meanwhile reads its answer back", async () => {
    parentConsentLink
      .mockResolvedValueOnce(link("pending"))
      .mockResolvedValueOnce(link("approved"));
    decideParentConsent.mockRejectedValue(
      new ApiError("consent_already_decided", "used", 409, {
        state: "approved",
      }),
    );
    render(<ParentConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("button", { name: "Decline" }),
    );

    expect(
      await screen.findByRole("heading", {
        name: "You approved Tobi Adeyemi's account",
      }),
    ).toBeInTheDocument();
  });

  it.each([
    ["expired", "This link has expired"],
    ["replaced", "A newer link was sent"],
  ] as const)("a %s link offers no buttons", async (state, heading) => {
    parentConsentLink.mockResolvedValue(link(state));
    render(<ParentConsentView token="t1" />);

    expect(
      await screen.findByRole("heading", { name: heading }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Approve" })).toBeNull();
  });

  it("a forged or unknown link is not valid", async () => {
    parentConsentLink.mockRejectedValue(
      new ApiError("not_found", "Not found", 404),
    );
    render(<ParentConsentView token="forged" />);

    expect(
      await screen.findByRole("heading", { name: "This link is not valid" }),
    ).toBeInTheDocument();
  });

  it("the child's own session is told only the parent can answer", async () => {
    parentConsentLink.mockRejectedValue(
      new ApiError("forbidden", "no", 403, { reason: "consent_self" }),
    );
    render(<ParentConsentView token="t1" />);

    expect(
      await screen.findByRole("heading", {
        name: "Only your parent or guardian can answer this",
      }),
    ).toBeInTheDocument();
    // The parent on the teen's device is told how to answer.
    expect(screen.getByText(/sign them out of Apparule/)).toBeInTheDocument();
  });

  it("writes the day as the email does", async () => {
    parentConsentLink.mockResolvedValue(link("pending"));
    render(<ParentConsentView token="t1" />);
    expect(await screen.findByText(/14 December 2026/)).toBeInTheDocument();
    expect(screen.queryByText(/December 14, 2026/)).toBeNull();
  });

  it("a declined page says the teen cannot use Apparule", async () => {
    parentConsentLink.mockResolvedValue(link("declined"));
    render(<ParentConsentView token="t1" />);
    expect(await screen.findByText(/cannot use Apparule/)).toBeInTheDocument();
    expect(screen.queryByText(/look around/)).toBeNull();
  });

  it("a failed answer keeps the buttons and says so", async () => {
    parentConsentLink.mockResolvedValue(link("pending"));
    decideParentConsent.mockRejectedValue(new Error("offline"));
    render(<ParentConsentView token="t1" />);

    await userEvent.click(
      await screen.findByRole("button", { name: "Approve" }),
    );

    await waitFor(() =>
      expect(screen.getByRole("alert")).toHaveTextContent(
        "Your answer was not saved",
      ),
    );
    expect(screen.getByRole("button", { name: "Approve" })).toBeEnabled();
  });
});

describe("the emailed link", () => {
  it("reads the token from the fragment, which no server sees", async () => {
    parentConsentLink.mockResolvedValue(link("pending"));
    window.history.replaceState(null, "", "/parent-consent#tok-in-fragment");
    render(<ParentConsentFromLink />);
    expect(
      await screen.findByRole("heading", {
        name: "Tobi Adeyemi asked to use Apparule",
      }),
    ).toBeInTheDocument();
    expect(parentConsentLink).toHaveBeenCalledWith("tok-in-fragment");
    window.history.replaceState(null, "", "/");
  });

  it("a link with no token is not valid", async () => {
    window.history.replaceState(null, "", "/parent-consent");
    render(<ParentConsentFromLink />);
    expect(
      await screen.findByRole("heading", { name: "This link is not valid" }),
    ).toBeInTheDocument();
    expect(parentConsentLink).not.toHaveBeenCalled();
    window.history.replaceState(null, "", "/");
  });

  it("the parent who approved can withdraw it", async () => {
    parentConsentLink.mockResolvedValue(link("approved"));
    decideParentConsent.mockResolvedValue(link("declined"));
    render(<ParentConsentView token="t1" />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Withdraw Approval" }),
    );
    expect(decideParentConsent).toHaveBeenCalledWith("t1", "withdraw");
    expect(
      await screen.findByRole("heading", {
        name: "You declined Tobi Adeyemi's account",
      }),
    ).toBeInTheDocument();
  });
});
