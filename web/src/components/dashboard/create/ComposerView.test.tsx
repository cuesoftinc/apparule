import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn() }),
}));

type Account = {
  username: string;
  display_name: string;
  designer: {
    enabled: boolean;
    kyc_complete: boolean;
    payouts_available?: boolean;
  };
  profile_location?: { city: string; state: string; country: string } | null;
};
let auth: { account: Account | null; status: string };
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => auth }));

const showToast = vi.fn();
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));

const uploadMedia = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    uploadMedia: (...a: unknown[]) => uploadMedia(...a),
    create: vi.fn(),
    askForReview: vi.fn(),
  },
  GATE_REFUSALS: ["refused_unsure"],
}));

vi.mock("@/models/repositories/reference-repo", () => ({
  referenceRepo: {
    countries: () =>
      Promise.resolve([
        { code: "GH", name: "Ghana", currency: "GHS" },
        { code: "NG", name: "Nigeria", currency: "NGN" },
      ]),
  },
}));

import { ApiError } from "@/lib/api";
import { resetCountriesForTest } from "@/controllers/use-countries";
import { ComposerView } from "./ComposerView";

const designer = (kyc = true, country: string | null = "NG"): Account => ({
  username: "amara",
  display_name: "Amara",
  designer: { enabled: true, kyc_complete: kyc },
  profile_location: country ? { city: "", state: "", country } : null,
});

const jpeg = (name = "a.jpg") =>
  new File([new ArrayBuffer(10)], name, { type: "image/jpeg" });

beforeEach(() => {
  push.mockReset();
  showToast.mockReset();
  uploadMedia.mockReset();
  window.localStorage.clear();
  vi.stubGlobal(
    "URL",
    Object.assign(URL, { createObjectURL: () => "blob:mock" }),
  );
  auth = { account: designer(), status: "ready" };
  resetCountriesForTest();
});

describe("ComposerView", () => {
  it("shows the loading state until the account is known", () => {
    auth = { account: null, status: "loading" };
    render(<ComposerView />);
    expect(screen.getByTestId("composer-loading")).toBeInTheDocument();
  });

  it("a non-designer sees the upsell, not the form", () => {
    auth = {
      account: {
        ...designer(),
        designer: { enabled: false, kyc_complete: false },
      },
      status: "ready",
    };
    render(<ComposerView />);
    expect(screen.getByTestId("become-designer")).toHaveAttribute(
      "href",
      "/dashboard/designer/onboarding",
    );
    expect(screen.queryByTestId("composer-publish")).toBeNull();
  });

  it("a designer sees the dropzone and a disabled Publish", () => {
    render(<ComposerView />);
    expect(screen.getByTestId("composer-dropzone")).toBeInTheDocument();
    expect(screen.getByTestId("composer-publish")).toBeDisabled();
  });

  it("a designer with no verified payout account sees the banner", async () => {
    auth = { account: designer(false), status: "ready" };
    render(<ComposerView />);
    await userEvent.click(
      screen.getByRole("button", { name: "Finish Verification" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/designer/onboarding");
  });

  it("an account the API never pays gets no verification banner", () => {
    auth = {
      account: {
        ...designer(false),
        designer: {
          enabled: true,
          kyc_complete: false,
          payouts_available: false,
        },
      },
      status: "ready",
    };
    render(<ComposerView />);
    expect(screen.getByTestId("composer-dropzone")).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Finish verification" }),
    ).not.toBeInTheDocument();
    expect(screen.queryByText(/payout account is verified/)).toBeNull();
    expect(
      screen
        .getByText(
          "Payouts aren't available on this account, so its looks don't take requests.",
        )
        .closest('[data-tone="info"]'),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Customers see this price on the look."),
    ).toBeInTheDocument();
    expect(screen.queryByText(/starting price/)).toBeNull();
    expect(screen.queryByText(/quote each request/)).toBeNull();
    expect(
      screen.queryByRole("switch", { name: "Quote on Request" }),
    ).not.toBeInTheDocument();
  });

  it("Publish needs a photo, a caption and a turnaround", async () => {
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    expect(screen.getByTestId("composer-publish")).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Turnaround"), "14");
    expect(screen.getByTestId("composer-publish")).toBeEnabled();
  });

  it("prices a look in the designer's own currency", async () => {
    auth = { account: designer(true, "GH"), status: "ready" };
    render(<ComposerView />);
    expect(await screen.findByText("GH₵")).toBeInTheDocument();
    expect(screen.getByLabelText("Base Price")).toBeEnabled();
    expect(screen.queryByText("₦")).toBeNull();
  });

  it("with no country, the price waits for one and says where to add it", async () => {
    auth = { account: designer(true, null), status: "ready" };
    render(<ComposerView />);
    expect(
      await screen.findByTestId("price-needs-country"),
    ).toBeInTheDocument();
    expect(screen.getByLabelText("Base Price")).toBeDisabled();
    expect(
      screen.getByRole("link", { name: "Profile Location" }),
    ).toHaveAttribute("href", "/dashboard/settings/location");
    expect(screen.queryByText("₦")).toBeNull();
  });

  it("Quote on Request disables the price", async () => {
    render(<ComposerView />);
    await userEvent.click(
      screen.getByRole("switch", { name: "Quote on Request" }),
    );
    expect(screen.getByLabelText("Base Price")).toBeDisabled();
  });

  it("style tags toggle and report pressed", async () => {
    render(<ComposerView />);
    const tag = screen.getByRole("button", { name: /^Adire$/ });
    expect(tag).toHaveAttribute("aria-pressed", "false");
    await userEvent.click(tag);
    expect(tag).toHaveAttribute("aria-pressed", "true");
  });

  it("Save Draft says so", async () => {
    render(<ComposerView />);
    await userEvent.click(screen.getByRole("button", { name: "Save Draft" }));
    expect(showToast).toHaveBeenCalledWith({
      kind: "success",
      message: "Draft saved",
    });
  });

  it("a refused photo opens Not Accepted", async () => {
    uploadMedia.mockRejectedValue(
      new ApiError("refused_unsure", "Not sure about this one.", 422, {
        appeal_token: "t",
      }),
    );
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    await userEvent.type(screen.getByLabelText("Turnaround"), "14");
    await userEvent.click(screen.getByTestId("composer-publish"));
    const dialog = await screen.findByTestId("not-accepted-dialog");
    expect(dialog).toHaveTextContent("This post was not accepted");
    expect(dialog).toHaveTextContent("Not sure about this one.");
    expect(
      screen.getByRole("button", { name: "Ask for Review" }),
    ).toBeInTheDocument();
  });

  it("a server failure shows the banner and keeps the form", async () => {
    uploadMedia.mockRejectedValue(new ApiError("upload_failed", "x", 503));
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    await userEvent.type(screen.getByLabelText("Turnaround"), "14");
    await userEvent.click(screen.getByTestId("composer-publish"));
    expect(await screen.findByTestId("composer-error")).toBeVisible();
    expect(screen.getByLabelText("Caption")).toHaveValue("Gown");
  });
});
