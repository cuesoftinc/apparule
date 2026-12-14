import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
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
const replaceAccount = vi.fn();
let auth: {
  account: Account | null;
  status: string;
  replaceAccount?: typeof replaceAccount;
};
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ replaceAccount, ...auth }),
}));
const updateMe = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { updateMe: (...a: unknown[]) => updateMe(...a) },
}));

const showToast = vi.fn();
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));

const uploadMedia = vi.fn();
const tagSuggestions = vi.fn();
const create = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    uploadMedia: (...a: unknown[]) => uploadMedia(...a),
    tagSuggestions: (...a: unknown[]) => tagSuggestions(...a),
    create: (...a: unknown[]) => create(...a),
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
  tagSuggestions.mockReset();
  create.mockReset();
  updateMe.mockReset();
  replaceAccount.mockReset();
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

  it("Publish enables with a photo and a caption, and says in words what is missing", async () => {
    render(<ComposerView />);
    const blockers = screen.getByTestId("publish-blockers");
    expect(blockers).toHaveTextContent("Add at least one photo.");
    expect(blockers).toHaveTextContent("Write a caption.");
    expect(screen.getByTestId("composer-publish")).toHaveAttribute(
      "aria-describedby",
      "publish-blockers",
    );
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    expect(screen.getByTestId("composer-publish")).toBeEnabled();
    expect(screen.queryByTestId("publish-blockers")).toBeNull();
    await userEvent.type(screen.getByLabelText("Turnaround"), "0");
    expect(screen.getByTestId("composer-publish")).toBeDisabled();
    expect(screen.getByTestId("publish-blockers")).toHaveTextContent(
      "Turnaround must be 1 to 365 days.",
    );
  });

  it("prices a look in the designer's own currency", async () => {
    auth = { account: designer(true, "GH"), status: "ready" };
    render(<ComposerView />);
    expect(await screen.findByText("GH₵")).toBeInTheDocument();
    expect(screen.getByLabelText("Base Price")).toBeEnabled();
    expect(screen.queryByText("₦")).toBeNull();
  });

  it("with no country, the designer picks one right there and the price opens", async () => {
    auth = { account: designer(true, null), status: "ready" };
    updateMe.mockResolvedValue(designer(true, "NG"));
    render(<ComposerView />);
    expect(
      await screen.findByTestId("price-needs-country"),
    ).toBeInTheDocument();
    expect(screen.getByLabelText("Base Price")).toBeDisabled();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.click(await screen.findByRole("option", { name: "Ghana" }));
    await waitFor(() =>
      expect(updateMe).toHaveBeenCalledWith({
        profile_location: { city: "", state: "", country: "GH" },
      }),
    );
    expect(replaceAccount).toHaveBeenCalledTimes(1);
  });

  it("Quote on Request disables the price", async () => {
    render(<ComposerView />);
    await userEvent.click(
      screen.getByRole("switch", { name: "Quote on Request" }),
    );
    expect(screen.getByLabelText("Base Price")).toBeDisabled();
  });

  it("a vocabulary tag is added as a removable chip and removed again", async () => {
    render(<ComposerView />);
    await userEvent.click(screen.getByRole("button", { name: "Adire" }));
    const chosen = screen.getByTestId("chosen-tags");
    expect(within(chosen).getByText("Adire")).toBeInTheDocument();
    expect(
      within(screen.getByTestId("vocabulary-tags")).queryByRole("button", {
        name: "Adire",
      }),
    ).toBeNull();
    await userEvent.click(
      within(chosen).getByRole("button", { name: "Remove Adire" }),
    );
    expect(screen.queryByTestId("chosen-tags")).toBeNull();
    expect(
      within(screen.getByTestId("vocabulary-tags")).getByRole("button", {
        name: "Adire",
      }),
    ).toBeInTheDocument();
  });

  it("the audience is one choice among Women, Men and Unisex", async () => {
    render(<ComposerView />);
    const audience = screen.getByTestId("audience-chips");
    const women = within(audience).getByRole("button", { name: "Women" });
    const men = within(audience).getByRole("button", { name: "Men" });
    await userEvent.click(women);
    expect(women).toHaveAttribute("aria-pressed", "true");
    await userEvent.click(men);
    expect(men).toHaveAttribute("aria-pressed", "true");
    expect(women).toHaveAttribute("aria-pressed", "false");
    expect(
      within(audience).getByRole("button", { name: "Unisex" }),
    ).toBeInTheDocument();
  });

  it("shows the suggested audience and tags once the picture is read, and Publish sends them audience first", async () => {
    let answer: (v: unknown) => void = () => undefined;
    uploadMedia.mockResolvedValue({ id: "m1", url: "/api/mock/v1/media/m1" });
    tagSuggestions.mockReturnValue(
      new Promise((resolve) => (answer = resolve)),
    );
    create.mockResolvedValue({ id: "p1" });
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    expect(await screen.findByTestId("tags-loading")).toBeInTheDocument();
    await waitFor(() =>
      expect(tagSuggestions).toHaveBeenCalledWith(
        ["m1"],
        "",
        expect.any(AbortSignal),
      ),
    );
    answer({
      audience: "men",
      tags: ["agbada", "traditional"],
      vocabulary: {
        audience: ["women", "men", "unisex"],
        garment: ["agbada", "dress"],
        occasion: ["traditional"],
        fabric: ["adire"],
      },
    });
    const chosen = await screen.findByTestId("chosen-tags");
    expect(screen.queryByTestId("tags-loading")).toBeNull();
    expect(within(chosen).getByText("Agbada")).toBeInTheDocument();
    expect(within(chosen).getByText("Traditional")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Men", pressed: true }),
    ).toBeInTheDocument();
    // Only the server's vocabulary is offered to add.
    const vocabulary = screen.getByTestId("vocabulary-tags");
    expect(
      within(vocabulary)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual(["Dress", "Adire"]);
    await userEvent.click(
      within(chosen).getByRole("button", { name: "Remove Traditional" }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Women" }));
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    await userEvent.type(screen.getByLabelText("Turnaround"), "14");
    await userEvent.click(screen.getByTestId("composer-publish"));
    await waitFor(() => expect(create).toHaveBeenCalled());
    expect(create.mock.calls[0]![0].style_tags).toEqual(["women", "agbada"]);
    // The picture went up once, for the suggestion; Publish reused it.
    expect(uploadMedia).toHaveBeenCalledTimes(1);
  });

  it("a tag picked while the suggestion loads stays on screen", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/api/mock/v1/media/m1" });
    tagSuggestions.mockReturnValue(new Promise(() => undefined));
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await screen.findByTestId("tags-loading");
    await userEvent.click(screen.getByRole("button", { name: "Dress" }));
    const chosen = screen.getByTestId("chosen-tags");
    expect(within(chosen).getByText("Dress")).toBeInTheDocument();
    expect(within(chosen).getByTestId("tags-loading")).toBeInTheDocument();
  });

  it("a suggestion that fails shows no error, keeps the pickers and still publishes", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/api/mock/v1/media/m1" });
    tagSuggestions.mockRejectedValue(new ApiError("rate_limited", "x", 429));
    create.mockResolvedValue({ id: "p1" });
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await waitFor(() => expect(tagSuggestions).toHaveBeenCalled());
    await waitFor(() =>
      expect(screen.queryByTestId("tags-loading")).toBeNull(),
    );
    expect(screen.queryByRole("alert")).toBeNull();
    expect(screen.queryByTestId("chosen-tags")).toBeNull();
    expect(screen.getByTestId("audience-chips")).toBeInTheDocument();
    expect(
      within(screen.getByTestId("vocabulary-tags")).getByRole("button", {
        name: "Gown",
      }),
    ).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    await userEvent.type(screen.getByLabelText("Turnaround"), "14");
    expect(screen.getByTestId("composer-publish")).toBeEnabled();
    await userEvent.click(screen.getByTestId("composer-publish"));
    await waitFor(() => expect(create).toHaveBeenCalled());
    expect(create.mock.calls[0]![0].style_tags).toEqual([]);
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

  it("a photo that fails to go up says why, keeps Publish off, and Retry sends it again", async () => {
    uploadMedia.mockRejectedValue(
      new ApiError("service_unavailable", "x", 503, {
        reason: "storage_unavailable",
      }),
    );
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    expect(await screen.findByTestId("early-upload-failed")).toHaveTextContent(
      "Uploads are briefly unavailable",
    );
    expect(screen.getByTestId("composer-publish")).toBeDisabled();
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m1" });
    await userEvent.click(screen.getByTestId("early-upload-retry"));
    await waitFor(() =>
      expect(screen.getByTestId("composer-publish")).toBeEnabled(),
    );
    expect(screen.queryByTestId("early-upload-failed")).toBeNull();
  });

  it("a server failure shows the banner and keeps the form", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m1" });
    create.mockRejectedValue(new ApiError("unknown_error", "x", 400));
    render(<ComposerView />);
    await userEvent.upload(screen.getByTestId("media-input"), jpeg());
    await userEvent.type(screen.getByLabelText("Caption"), "Gown");
    await userEvent.type(screen.getByLabelText("Turnaround"), "14");
    await waitFor(() =>
      expect(screen.getByTestId("composer-publish")).toBeEnabled(),
    );
    await userEvent.click(screen.getByTestId("composer-publish"));
    expect(await screen.findByTestId("composer-error")).toBeVisible();
    expect(screen.getByLabelText("Caption")).toHaveValue("Gown");
  });
});
