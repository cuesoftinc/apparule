import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { Post } from "@/models/entities/post";
import { fixtureEstimate, fixtureRateCard } from "./fixtures";

const rateCard = vi.fn();
const estimate = vi.fn();
const create = vi.fn();
const submit = vi.fn();
const posts = vi.fn();
vi.mock("@/models/repositories/ads-repo", () => ({
  adsRepo: {
    rateCard: (...a: unknown[]) => rateCard(...a),
    estimate: (...a: unknown[]) => estimate(...a),
    create: (...a: unknown[]) => create(...a),
    submit: (...a: unknown[]) => submit(...a),
  },
}));
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: { posts: (...a: unknown[]) => posts(...a) },
}));
const where = vi.hoisted(() => ({ country: "NG" as string | null }));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      username: "amara.designs",
      profile_location: where.country
        ? { city: "City", state: "", country: where.country }
        : null,
    },
  }),
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { BoostDialog } from "./BoostDialog";

const post: Post = {
  id: "p1",
  designer: {
    id: "d",
    username: "amara.designs",
    display_name: "Amara",
    avatar_url: null,
    verified: true,
  },
  caption: "Strapless Ankara dress, cut to your measurements.",
  style_tags: ["Ankara"],
  base_price_cents: null,
  currency: "NGN",
  turnaround_days: 7,
  media: [
    {
      id: "m1",
      post_id: "p1",
      url: "/demo/outfit-w10.jpg",
      position: 0,
      alt_text: "",
      width: 4,
      height: 5,
    },
  ],
  like_count: 4700,
  comment_count: 86,
  liked: false,
  saved: false,
  created_at: "2026-12-01T00:00:00Z",
};

beforeEach(() => {
  where.country = "NG";
  push.mockReset();
  rateCard.mockReset().mockResolvedValue(fixtureRateCard);
  estimate.mockReset().mockResolvedValue({
    ...fixtureEstimate,
    impressions: { low: 9600, high: 16000 },
    reach: { low: 1900, high: 3200 },
  });
  create.mockReset().mockResolvedValue({ id: "camp-boost" });
  submit.mockReset().mockResolvedValue({ id: "camp-boost" });
  posts.mockReset().mockResolvedValue({ items: [post], next_cursor: null });
});

describe("BoostDialog (AD6)", () => {
  it("prices a boost in the account's own currency and audience", async () => {
    where.country = "DE";
    rateCard.mockResolvedValue({ ...fixtureRateCard, currency: "EUR" });
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    expect(await screen.findByText(post.caption)).toBeInTheDocument();
    expect(rateCard).toHaveBeenCalledWith("EUR");
    await waitFor(() =>
      expect(estimate).toHaveBeenLastCalledWith(
        expect.objectContaining({
          currency: "EUR",
          audience: { kind: "everyone", regions: [{ country: "DE" }] },
        }),
      ),
    );
  });

  it("with no currency known it asks, never assuming one", async () => {
    where.country = null;
    const language = vi.spyOn(navigator, "language", "get");
    language.mockReturnValue("en");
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
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    const usd = await screen.findByRole("button", { name: /USD/ });
    expect(rateCard).toHaveBeenCalledWith(undefined);
    expect(screen.queryByRole("button", { name: /GBP/ })).toBeNull();
    expect(screen.queryByRole("slider")).toBeNull();
    await user.click(usd);
    expect(
      await screen.findByRole("slider", { name: "Total budget" }),
    ).toBeInTheDocument();
    expect(rateCard).toHaveBeenLastCalledWith("USD");
    await waitFor(() =>
      expect(estimate).toHaveBeenLastCalledWith(
        expect.objectContaining({
          currency: "USD",
          audience: { kind: "everyone", regions: [] },
        }),
      ),
    );
    language.mockRestore();
  });

  it("a currency ads are not sold in falls back to the server's choice", async () => {
    where.country = "JP";
    rateCard.mockImplementation((currency?: string) =>
      currency === "JPY"
        ? Promise.reject(
            new ApiError("currency_unsupported", "Not for ads", 422),
          )
        : Promise.resolve({
            ...fixtureRateCard,
            currency: "",
            placements: [],
            min_budget_minor: 0,
          }),
    );
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    expect(await screen.findByText("Choose a currency")).toBeInTheDocument();
    expect(rateCard).toHaveBeenCalledWith("JPY");
    expect(rateCard).toHaveBeenLastCalledWith(undefined);
  });

  it("shows the post, a budget from the minimum to four times it, and the price", async () => {
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    expect(await screen.findByText(post.caption)).toBeInTheDocument();
    expect(screen.getByText("4.7k likes · 86 comments")).toBeInTheDocument();
    expect(screen.getByText("Min ₦12,500")).toBeInTheDocument();
    expect(screen.getByText("Max ₦50,000")).toBeInTheDocument();
    const slider = screen.getByRole("slider", { name: "Total budget" });
    expect(slider).toHaveAttribute("min", "1250000");
    expect(slider).toHaveAttribute("max", "5000000");
    expect(screen.getByRole("button", { name: "7 Days" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(
      await screen.findByText("12,800 impressions at ₦2,500 per 1,000."),
    ).toBeInTheDocument();
  });

  it("moving the slider changes the price on the button and asks for a new estimate", async () => {
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    const slider = await screen.findByRole("slider", { name: "Total budget" });
    fireEvent.change(slider, { target: { value: "2500000" } });
    expect(
      screen.getByRole("button", { name: "Boost for ₦25,000" }),
    ).toBeInTheDocument();
    await waitFor(() =>
      expect(estimate).toHaveBeenLastCalledWith(
        expect.objectContaining({ budget_minor: 2_500_000 }),
      ),
    );
  });

  it("Boost saves the campaign, submits it and opens its review", async () => {
    const user = userEvent.setup();
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    await user.click(await screen.findByRole("button", { name: "14 Days" }));
    await user.click(screen.getByRole("button", { name: /^Boost for/ }));
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/ads/camp-boost/review"),
    );
    expect(create.mock.calls[0][0]).toMatchObject({
      currency: "NGN",
      placements: ["feed"],
      creative: { kind: "promoted_post", post_id: "p1" },
    });
    expect(submit).toHaveBeenCalledWith("camp-boost");
  });

  it("a boost the server refuses says Budget is too low", async () => {
    const user = userEvent.setup();
    create.mockRejectedValue(new ApiError("budget_too_low", "x", 422));
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    await user.click(await screen.findByRole("button", { name: /^Boost for/ }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Budget is too low",
    );
  });

  it("shows the bones of the dialog while the price loads", () => {
    rateCard.mockReturnValue(new Promise(() => undefined));
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    expect(
      screen.getByRole("status", { name: "Loading the price" }),
    ).toBeInTheDocument();
  });

  it("a price that cannot load offers Try Again", async () => {
    rateCard.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    const user = userEvent.setup();
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    expect(
      await screen.findByText("Couldn’t load the price"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByRole("slider", { name: "Total budget" }),
    ).toBeInTheDocument();
  });

  it("a post that is not yours cannot be boosted", async () => {
    const onClose = vi.fn();
    const user = userEvent.setup();
    render(<BoostDialog postId="someone-elses" onClose={onClose} />);
    expect(
      await screen.findByText("Boost is for your own posts"),
    ).toBeInTheDocument();
    await user.click(
      within(screen.getByTestId("boost-dialog")).getByRole("button", {
        name: "Close",
      }),
    );
    expect(onClose).toHaveBeenCalled();
  });

  it("a customer account is told boost is for your own posts", async () => {
    rateCard.mockRejectedValue(
      new ApiError("forbidden", "x", 403, { reason: "designer_required" }),
    );
    render(<BoostDialog postId="p1" onClose={vi.fn()} />);
    expect(
      await screen.findByText("Boost is for your own posts"),
    ).toBeInTheDocument();
  });
});
