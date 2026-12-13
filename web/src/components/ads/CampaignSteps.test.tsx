import { expectGlyph } from "@/components/ui/test-glyph";
import { Megaphone } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { Post } from "@/models/entities/post";
import { fixtureEstimate, fixtureRateCard } from "./fixtures";

const rateCard = vi.fn();
const estimate = vi.fn();
const create = vi.fn();
const update = vi.fn();
const submit = vi.fn();
const campaign = vi.fn();
const posts = vi.fn();
vi.mock("@/models/repositories/ads-repo", () => ({
  adsRepo: {
    rateCard: (...a: unknown[]) => rateCard(...a),
    estimate: (...a: unknown[]) => estimate(...a),
    create: (...a: unknown[]) => create(...a),
    update: (...a: unknown[]) => update(...a),
    submit: (...a: unknown[]) => submit(...a),
    campaign: (...a: unknown[]) => campaign(...a),
  },
}));
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: { posts: (...a: unknown[]) => posts(...a) },
}));
vi.mock("@/models/repositories/reference-repo", () => ({
  referenceRepo: {
    countries: () =>
      Promise.resolve([
        { code: "GH", name: "Ghana", currency: "GHS" },
        { code: "JP", name: "Japan", currency: "JPY" },
        { code: "NG", name: "Nigeria", currency: "NGN" },
      ]),
  },
}));

const account = {
  username: "amara.designs",
  profile_location: { city: "Lagos", state: "Lagos", country: "NG" },
};
const authState = { account } as { account: typeof account | null };
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: authState.account }),
}));

const push = vi.fn();
let pathname = "/dashboard/ads/new/creative";
let search = "";
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
  usePathname: () => pathname,
  useSearchParams: () => new URLSearchParams(search),
}));

import { AdDraftProvider } from "@/controllers/use-ad-draft";
import { AudienceStep } from "./AudienceStep";
import { BudgetStep } from "./BudgetStep";
import { CreativeStep, headlineFrom } from "./CreativeStep";
import { ReviewStep } from "./ReviewStep";

const post = (id: string, caption: string): Post => ({
  id,
  designer: {
    id: "d",
    username: "amara.designs",
    display_name: "Amara",
    avatar_url: null,
    verified: true,
  },
  caption,
  style_tags: ["Ankara", "Unlisted"],
  base_price_cents: null,
  currency: "NGN",
  turnaround_days: 7,
  media: [
    {
      id: `m-${id}`,
      post_id: id,
      url: `/demo/outfit-${id}.jpg`,
      position: 0,
      alt_text: "",
      width: 4,
      height: 5,
    },
  ],
  like_count: 10,
  comment_count: 1,
  liked: false,
  saved: false,
  created_at: "2026-12-01T00:00:00Z",
});

const looks = () => ({
  items: [
    post("w10", "Ankara wrap dress, made to measure. Free shipping."),
    post("w00", "Aso Oke Agbada for the groom"),
    post("w14", "Iro and Buba"),
  ],
  next_cursor: null,
});

function mount(ui: React.ReactElement) {
  return render(<AdDraftProvider>{ui}</AdDraftProvider>);
}

beforeEach(() => {
  window.sessionStorage.clear();
  pathname = "/dashboard/ads/new/creative";
  search = "";
  authState.account = account;
  push.mockReset();
  rateCard.mockReset().mockResolvedValue(fixtureRateCard);
  estimate.mockReset().mockResolvedValue(fixtureEstimate);
  create.mockReset().mockResolvedValue({ id: "camp-new" });
  update.mockReset().mockResolvedValue({ id: "camp-new" });
  submit.mockReset().mockResolvedValue({ id: "camp-new", status: "in_review" });
  campaign.mockReset();
  posts.mockReset().mockResolvedValue(looks());
});

describe("headlineFrom", () => {
  it("takes the first sentence and keeps it within 40 characters", () => {
    expect(
      headlineFrom("Ankara wrap dress, made to measure. Free shipping."),
    ).toBe("Ankara wrap dress, made to measure");
    const long = headlineFrom(
      "A very long first sentence that goes on well past the limit",
    );
    expect(long.length).toBeGreaterThan(0);
    expect(long.length).toBeLessThanOrEqual(40);
  });
});

describe("CreativeStep (AD7)", () => {
  it("lists your looks, and Continue waits for one", async () => {
    const user = userEvent.setup();
    mount(<CreativeStep />);
    const radios = await screen.findAllByRole("radio");
    expect(radios).toHaveLength(3);
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
    await user.click(radios[0]);
    expect(radios[0]).toHaveAttribute("aria-checked", "true");
    expect(screen.getByRole("textbox", { name: "Headline" })).toHaveValue(
      "Ankara wrap dress, made to measure",
    );
    expect(screen.getByText("34 of 40 characters")).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Continue" }));
    expect(push).toHaveBeenCalledWith("/dashboard/ads/new/audience");
  });

  it("a typed headline survives choosing a look, and Continue says what it waits for", async () => {
    const user = userEvent.setup();
    mount(<CreativeStep />);
    const radios = await screen.findAllByRole("radio");
    expect(screen.getByText("Choose a look to continue.")).toBeInTheDocument();
    await user.type(
      screen.getByRole("textbox", { name: "Headline" }),
      "Emerald gown",
    );
    await user.click(radios[0]);
    expect(screen.getByRole("textbox", { name: "Headline" })).toHaveValue(
      "Emerald gown",
    );
  });

  it("the headline stops at 40 characters", async () => {
    const user = userEvent.setup();
    mount(<CreativeStep />);
    await user.click((await screen.findAllByRole("radio"))[1]);
    const field = screen.getByRole("textbox", { name: "Headline" });
    await user.clear(field);
    await user.type(field, "x".repeat(60));
    expect((field as HTMLInputElement).value).toHaveLength(40);
  });

  it("switches between a Feed Post and a Story", async () => {
    const user = userEvent.setup();
    mount(<CreativeStep />);
    await screen.findAllByRole("radio");
    expect(screen.getByRole("button", { name: "Feed Post" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    await user.click(screen.getByRole("button", { name: "Story" }));
    expect(screen.getByRole("button", { name: "Story" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(
      screen.getByRole("radiogroup", { name: "Picture for the story ad" }),
    ).toBeInTheDocument();
  });

  it("no looks yet asks for a post first", async () => {
    posts.mockResolvedValue({ items: [], next_cursor: null });
    mount(<CreativeStep />);
    expect(
      await screen.findByText("Nothing to promote yet"),
    ).toBeInTheDocument();
    expectGlyph(document.body, Megaphone);
    expect(screen.getByRole("link", { name: "Create a Post" })).toHaveAttribute(
      "href",
      "/dashboard/create",
    );
  });

  it("looks that fail to load say so and Try Again loads them again", async () => {
    posts.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    const user = userEvent.setup();
    mount(<CreativeStep />);
    expect(
      await screen.findByText("Couldn’t load your posts"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect((await screen.findAllByRole("radio")).length).toBe(3);
  });

  it("an account that cannot buy ads sees no steps, only why", async () => {
    rateCard.mockRejectedValue(
      new ApiError("forbidden", "x", 403, { reason: "designer_required" }),
    );
    mount(<CreativeStep />);
    expect(
      await screen.findByText("Ads are for designers and brands"),
    ).toBeInTheDocument();
    expectGlyph(document.body, Megaphone);
    expect(
      screen.queryByRole("button", { name: "Continue" }),
    ).not.toBeInTheDocument();
  });

  it("shows the four progress bars' caption and the step rail's back link", async () => {
    mount(<CreativeStep />);
    expect(
      await screen.findByText("Step 1 of 4 · Creative"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Back to campaigns" }),
    ).toHaveAttribute("href", "/dashboard/ads");
  });

  it("Copy to New Campaign prefills the draft from the ended campaign", async () => {
    search = "copy=camp-blue-gown";
    campaign.mockResolvedValue({
      id: "camp-blue-gown",
      name: "Blue Ankara Gown",
      status: "ended",
      placements: ["feed"],
      audience: { kind: "followers" },
      creative: {
        kind: "promoted_post",
        post_id: "w05",
        media_url: "/demo/outfit-w05.jpg",
        headline: "Blue gown",
        cta: "request_look",
      },
      currency: "NGN",
      budget_minor: 1_250_000,
      spent_minor: 1_250_000,
      starts_at: "2026-11-20T09:00:00Z",
      ends_at: "2026-11-27T09:00:00Z",
    });
    mount(<CreativeStep />);
    await waitFor(() =>
      expect(screen.getByRole("textbox", { name: "Headline" })).toHaveValue(
        "Blue gown",
      ),
    );
  });
});

describe("AudienceStep (AD8)", () => {
  beforeEach(() => {
    pathname = "/dashboard/ads/new/audience";
  });

  it("offers Everyone, Followers and Interests, and the people it reaches", async () => {
    mount(<AudienceStep />);
    expect(
      await screen.findByText("About 18.4k people can see this"),
    ).toBeInTheDocument();
    const radios = screen.getAllByRole("radio");
    expect(radios.map((r) => r.textContent)).toEqual([
      "EveryoneAnyone who uses Apparule in your area.",
      "FollowersPeople who already follow you.",
      "InterestsPeople who like what you make, like Ankara or Aso Oke.",
    ]);
    expect(radios[2]).toHaveAttribute("aria-checked", "true");
  });

  it("Interests needs a style before Continue", async () => {
    const user = userEvent.setup();
    mount(<AudienceStep />);
    await screen.findByText("About 18.4k people can see this");
    expect(screen.getByText("Pick at least one style")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
    await user.click(screen.getByRole("button", { name: "Ankara" }));
    expect(screen.getByRole("button", { name: "Continue" })).toBeEnabled();
    await user.click(screen.getByRole("button", { name: "Continue" }));
    expect(push).toHaveBeenCalledWith("/dashboard/ads/new/budget");
  });

  it("Everyone and Followers need no style", async () => {
    const user = userEvent.setup();
    mount(<AudienceStep />);
    await screen.findByText("About 18.4k people can see this");
    await user.click(screen.getByRole("radio", { name: /^Everyone/ }));
    expect(
      screen.queryByRole("group", { name: "Styles" }),
    ).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeEnabled();
  });

  it("an audience under 1,000 reads Under 1,000 people", async () => {
    estimate.mockResolvedValue({ ...fixtureEstimate, audience_size: 640 });
    mount(<AudienceStep />);
    expect(
      await screen.findByText("Under 1,000 people can see this"),
    ).toBeInTheDocument();
  });

  it("a budget not chosen yet leaves no endless skeleton", async () => {
    estimate.mockRejectedValue(
      new ApiError("budget_too_low", "x", 422, { min_budget_minor: 1_250_000 }),
    );
    mount(<AudienceStep />);
    expect(
      await screen.findByText("Your audience is ready"),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("status", { name: "Estimating the audience" }),
    ).toBeNull();
  });

  it("an estimate refused for having no budget yet is not a load failure", async () => {
    estimate.mockRejectedValue(
      new ApiError("validation_failed", "Enter a budget", 422, {
        field: "budget_minor",
      }),
    );
    mount(<AudienceStep />);
    expect(
      await screen.findByText("Your audience is ready"),
    ).toBeInTheDocument();
    expect(screen.queryByText("Couldn’t load audiences")).toBeNull();
  });

  it("an estimate that fails says audiences could not load", async () => {
    estimate.mockRejectedValue(new ApiError("internal", "x", 500));
    mount(<AudienceStep />);
    expect(
      await screen.findByText("Couldn’t load audiences"),
    ).toBeInTheDocument();
  });

  it("a new draft runs in the account's own country, by its name from the API", async () => {
    authState.account = {
      username: "amara.designs",
      profile_location: { city: "", state: "", country: "JP" },
    };
    mount(<AudienceStep />);
    expect(await screen.findByLabelText("Location")).toHaveTextContent("Japan");
    await waitFor(() => expect(estimate).toHaveBeenCalled());
    expect(estimate.mock.calls.at(-1)![0].audience.regions).toEqual([
      { country: "JP" },
    ]);
  });

  it("with no country on the account it runs in the viewer's region, else everywhere", async () => {
    const language = vi.spyOn(navigator, "language", "get");
    try {
      authState.account = {
        username: "amara.designs",
        profile_location: null,
      } as unknown as typeof account;
      language.mockReturnValue("en-GH");
      const view = mount(<AudienceStep />);
      expect(await screen.findByLabelText("Location")).toHaveTextContent(
        "Ghana",
      );
      // No currency is assumed: the card is asked for the viewer's region's.
      expect(rateCard).toHaveBeenCalledWith(undefined, "GH");
      view.unmount();
      window.sessionStorage.clear();
      estimate.mockClear();
      language.mockReturnValue("en");
      mount(<AudienceStep />);
      expect(await screen.findByLabelText("Location")).toHaveTextContent(
        "Everywhere",
      );
      await waitFor(() => expect(estimate).toHaveBeenCalled());
      expect(estimate.mock.calls.at(-1)![0].audience.regions).toEqual([]);
      expect(rateCard).toHaveBeenLastCalledWith(undefined, null);
    } finally {
      language.mockRestore();
    }
  });
});

describe("BudgetStep (AD9)", () => {
  beforeEach(() => {
    pathname = "/dashboard/ads/new/budget";
  });

  it("starts on the minimum, in naira, with the estimate it buys", async () => {
    mount(<BudgetStep />);
    expect(await screen.findByDisplayValue("12,500")).toBeInTheDocument();
    expect(screen.getByText("Minimum 12,500")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Currency, Nigerian Naira (₦)" }),
    ).toBeInTheDocument();
    expect(await screen.findByText("1.0k")).toBeInTheDocument();
    expect(
      screen.getByText("5k impressions at ₦2,500 per 1,000."),
    ).toBeInTheDocument();
  });

  it("a budget under the minimum is refused with the least it needs", async () => {
    const user = userEvent.setup();
    mount(<BudgetStep />);
    const field = await screen.findByDisplayValue("12,500");
    await user.clear(field);
    await user.type(field, "5000");
    expect(screen.getByText("Enter at least 12,500")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("only digits go into the budget", async () => {
    const user = userEvent.setup();
    mount(<BudgetStep />);
    const field = await screen.findByDisplayValue("12,500");
    await user.clear(field);
    await user.type(field, "2a0b,000");
    expect(field).toHaveValue("20,000");
  });

  it("the currency dialog changes the currency and asks the rate card again", async () => {
    const user = userEvent.setup();
    rateCard.mockImplementation((currency?: string) =>
      Promise.resolve(
        currency === "USD"
          ? {
              ...fixtureRateCard,
              currency: "USD",
              min_budget_minor: 1000,
              placements: [
                { placement: "feed", cpm_minor: 200, min_budget_minor: 1000 },
                { placement: "story", cpm_minor: 240, min_budget_minor: 1200 },
              ],
            }
          : fixtureRateCard,
      ),
    );
    mount(<BudgetStep />);
    await user.click(
      await screen.findByRole("button", {
        name: "Currency, Nigerian Naira (₦)",
      }),
    );
    await user.click(screen.getByRole("radio", { name: /Dollar/ }));
    expect(
      await screen.findByRole("button", { name: "Currency, US Dollar ($)" }),
    ).toBeInTheDocument();
    expect(rateCard).toHaveBeenLastCalledWith("USD");
    expect(await screen.findByText("Minimum 10")).toBeInTheDocument();
  });

  it("a card with no currency of the account's own asks for one before any amount", async () => {
    const user = userEvent.setup();
    rateCard.mockImplementation((currency?: string) =>
      Promise.resolve(
        currency
          ? { ...fixtureRateCard, currency }
          : {
              ...fixtureRateCard,
              currency: "",
              placements: [],
              min_budget_minor: 0,
            },
      ),
    );
    mount(<BudgetStep />);
    const choose = await screen.findByRole("button", {
      name: "Currency, Choose a currency",
    });
    expect(screen.queryByRole("textbox", { name: /Budget/ })).toBeNull();
    await user.click(choose);
    await user.click(screen.getByRole("radio", { name: /Dollar/ }));
    expect(
      await screen.findByRole("button", { name: "Currency, US Dollar ($)" }),
    ).toBeInTheDocument();
    expect(rateCard).toHaveBeenLastCalledWith("USD");
  });

  it("a start day that is not before the end day is refused", async () => {
    window.sessionStorage.setItem(
      "apparule.ads.draft",
      JSON.stringify({
        creativeKind: "feed",
        postId: "p",
        mediaId: null,
        mediaUrl: null,
        postTitle: "",
        headline: "x",
        cta: "view_look",
        audienceKind: "everyone",
        styleTags: [],
        country: "NG",
        ageRange: "18-45",
        currency: "NGN",
        budgetText: "",
        startDate: "2099-12-10",
        endDate: "2099-12-10",
        startTime: "09:00",
        campaignId: null,
      }),
    );
    mount(<BudgetStep />);
    expect(
      await screen.findByText("The end day comes after the start day"),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
  });

  it("opens the date dialog from the start date and the time dialog from the time", async () => {
    const user = userEvent.setup();
    mount(<BudgetStep />);
    await user.click(
      await screen.findByRole("button", { name: /^Start Date:/ }),
    );
    expect(screen.getByText("Select Dates")).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Cancel" }));
    await user.click(screen.getByRole("button", { name: /^Start Time:/ }));
    expect(screen.getByTestId("time-picker")).toBeInTheDocument();
  });

  it("budget options that fail to load say so", async () => {
    rateCard.mockRejectedValue(new ApiError("internal", "x", 500));
    mount(<BudgetStep />);
    expect(
      await screen.findByText("Couldn’t load budget options"),
    ).toBeInTheDocument();
  });
});

describe("ReviewStep (AD10)", () => {
  beforeEach(() => {
    pathname = "/dashboard/ads/new/review";
    window.sessionStorage.setItem(
      "apparule.ads.draft",
      JSON.stringify({
        creativeKind: "feed",
        postId: "w10",
        mediaId: "m-w10",
        mediaUrl: "/demo/outfit-w10.jpg",
        postTitle: "Ankara wrap dress",
        headline: "Ankara wrap dress, made to measure",
        cta: "view_look",
        audienceKind: "interests",
        styleTags: ["Ankara"],
        country: "NG",
        ageRange: "18-45",
        currency: "NGN",
        budgetText: "12,500",
        startDate: "2099-12-10",
        endDate: "2099-12-17",
        startTime: "09:00",
        campaignId: null,
      }),
    );
  });

  it("summarises the ad and adds 7.5% VAT on top of the budget for Nigeria", async () => {
    mount(<ReviewStep />);
    expect(
      await screen.findByText("Ankara wrap dress, made to measure"),
    ).toBeInTheDocument();
    const summary = screen.getByTestId("ad-summary");
    expect(summary).toHaveTextContent("Budget₦12,500.00");
    expect(summary).toHaveTextContent(
      "VAT 7.5% (advertiser in Nigeria)₦937.50",
    );
    expect(summary).toHaveTextContent("Interests · Nigeria · 18 to 45");
    expect(summary).toHaveTextContent("10 to 17 Dec 2099, 09:00");
    expect(screen.getByText("₦13,437.50")).toBeInTheDocument();
  });

  it("an advertiser outside Nigeria is zero-rated with the reason printed", async () => {
    authState.account = {
      username: "amara.designs",
      profile_location: { city: "London", state: "", country: "GB" },
    };
    mount(<ReviewStep />);
    const summary = await screen.findByTestId("ad-summary");
    expect(summary).toHaveTextContent(
      "VAT 0% (zero-rated, advertiser outside Nigeria)₦0.00",
    );
  });

  it("Submit for Review saves the draft, submits it and opens the review", async () => {
    const user = userEvent.setup();
    mount(<ReviewStep />);
    await user.click(
      await screen.findByRole("button", { name: "Submit for Review" }),
    );
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/ads/camp-new/review"),
    );
    expect(create).toHaveBeenCalledOnce();
    const body = create.mock.calls[0][0];
    expect(body).toMatchObject({
      currency: "NGN",
      budget_minor: 1_250_000,
      placements: ["feed"],
      creative: { kind: "promoted_post", post_id: "w10", cta: "view_look" },
      audience: { kind: "interests", style_tags: ["Ankara"] },
    });
    expect(submit).toHaveBeenCalledWith("camp-new");
    expect(window.sessionStorage.getItem("apparule.ads.draft")).toBeNull();
  });

  it("a failed submit says so and Try Again reuses the saved draft", async () => {
    const user = userEvent.setup();
    submit.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    mount(<ReviewStep />);
    await user.click(
      await screen.findByRole("button", { name: "Submit for Review" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t submit",
    );
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    await waitFor(() => expect(push).toHaveBeenCalled());
    expect(create).toHaveBeenCalledOnce();
    expect(update).toHaveBeenCalledWith("camp-new", expect.any(Object));
    expect(submit).toHaveBeenCalledTimes(2);
  });

  it("a budget the server refuses is named, not hidden", async () => {
    const user = userEvent.setup();
    create.mockRejectedValue(new ApiError("budget_too_low", "x", 422));
    mount(<ReviewStep />);
    await user.click(
      await screen.findByRole("button", { name: "Submit for Review" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Your budget is under the minimum",
    );
  });

  it("with nothing chosen there is nothing to submit", async () => {
    window.sessionStorage.clear();
    mount(<ReviewStep />);
    expect(
      await screen.findByText("Choose a look and a budget first."),
    ).toBeInTheDocument();
    expect(screen.getByText("Nothing to review yet")).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Submit for Review" }),
    ).toBeNull();
    expect(screen.getByRole("link", { name: "Choose a Look" })).toHaveAttribute(
      "href",
      "/dashboard/ads/new/creative",
    );
  });

  it("a summary that cannot load says so", async () => {
    rateCard.mockRejectedValue(new ApiError("internal", "x", 500));
    mount(<ReviewStep />);
    expect(
      await screen.findByText("Couldn’t load your summary"),
    ).toBeInTheDocument();
  });
});
