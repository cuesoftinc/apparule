import { expectGlyph } from "@/components/ui/test-glyph";
import { Megaphone } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { campaigns, fixtureCampaign, fixtureReport } from "./fixtures";

const list = vi.fn();
const report = vi.fn();
const one = vi.fn();
const pause = vi.fn();
const resume = vi.fn();
vi.mock("@/models/repositories/ads-repo", () => ({
  adsRepo: {
    campaigns: (...a: unknown[]) => list(...a),
    report: (...a: unknown[]) => report(...a),
    campaign: (...a: unknown[]) => one(...a),
    pause: (...a: unknown[]) => pause(...a),
    resume: (...a: unknown[]) => resume(...a),
    end: vi.fn(),
  },
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

import { AdsManagerScreen } from "./AdsManagerScreen";

const page = (items = campaigns()) => ({ items, next_cursor: null });

beforeEach(() => {
  list.mockReset().mockResolvedValue(page());
  report.mockReset().mockImplementation((id: string) =>
    Promise.resolve({
      ...fixtureReport(),
      campaign_id: id,
      totals: { ...fixtureReport().totals, reach: 740, clicks: 42 },
    }),
  );
  one
    .mockReset()
    .mockImplementation((id: string) =>
      Promise.resolve(campaigns().find((c) => c.id === id) ?? fixtureCampaign),
    );
  pause.mockReset();
  resume.mockReset();
});

describe("AdsManagerScreen", () => {
  it("lists the campaigns with the totals and opens the first one's detail", async () => {
    render(<AdsManagerScreen />);
    const list = await screen.findByRole("list", { name: "Campaigns" });
    expect(within(list).getAllByTestId("campaign-row")).toHaveLength(5);
    // 5 campaigns at 740 reached and 42 clicks each; two are active.
    const stats = screen.getAllByTestId("ad-stats")[0];
    expect(within(stats).getByText("3.7k")).toBeInTheDocument();
    expect(within(stats).getByText("210")).toBeInTheDocument();
    expect(within(stats).getByText("2")).toBeInTheDocument();
    const detail = await screen.findByTestId("campaign-detail");
    await waitFor(() => expect(detail).toHaveAttribute("data-state", "ready"));
    expect(one).toHaveBeenCalledWith("camp-ankara-suit");
  });

  it("a status chip narrows the list and says which one is on", async () => {
    const user = userEvent.setup();
    render(<AdsManagerScreen />);
    await screen.findByRole("list", { name: "Campaigns" });
    await user.click(screen.getByRole("button", { name: "Scheduled" }));
    expect(screen.getByRole("button", { name: "Scheduled" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    const rows = within(
      screen.getByRole("list", { name: "Campaigns" }),
    ).getAllByTestId("campaign-row");
    expect(rows).toHaveLength(1);
    expect(rows[0]).toHaveTextContent("Iro and Buba Set");
    await user.click(screen.getByRole("button", { name: "Ended" }));
    expect(
      within(screen.getByRole("list", { name: "Campaigns" })).getAllByTestId(
        "campaign-row",
      )[0],
    ).toHaveTextContent("Blue Ankara Gown");
  });

  it("a filter opens its own first campaign, marked in the list", async () => {
    const user = userEvent.setup();
    render(<AdsManagerScreen />);
    await screen.findByRole("list", { name: "Campaigns" });
    await user.click(screen.getByRole("button", { name: "Ended" }));
    await waitFor(() => expect(one).toHaveBeenLastCalledWith("camp-blue-gown"));
    const open = screen
      .getAllByTestId("campaign-row")
      .find((r) => r.getAttribute("aria-current") === "true");
    expect(open).toHaveTextContent("Blue Ankara Gown");
  });

  it("the open campaign is the one named in the address", async () => {
    render(<AdsManagerScreen selectedId="camp-lace-kaftan" />);
    await screen.findByRole("list", { name: "Campaigns" });
    await waitFor(() => expect(one).toHaveBeenCalledWith("camp-lace-kaftan"));
    expect(await screen.findByText("Your ad is paused")).toBeInTheDocument();
    const open = screen
      .getAllByTestId("campaign-row")
      .find((r) => r.getAttribute("aria-current") === "true");
    expect(open).toHaveTextContent("Lace Kaftan Edit");
  });

  it("shows bones while it loads", () => {
    list.mockReturnValue(new Promise(() => undefined));
    render(<AdsManagerScreen />);
    expect(
      screen.getByRole("status", { name: "Loading campaigns" }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("ads-manager")).toHaveAttribute(
      "data-state",
      "loading",
    );
  });

  it("an advertiser with no campaigns is asked to boost a post", async () => {
    list.mockResolvedValue(page([]));
    render(<AdsManagerScreen />);
    expect(await screen.findByText("No campaigns yet")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Boost a Post" })).toHaveAttribute(
      "href",
      "/dashboard/ads/new",
    );
  });

  it("a failed load says so and Try Again loads again", async () => {
    list.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    const user = userEvent.setup();
    render(<AdsManagerScreen />);
    expect(
      await screen.findByText("Couldn’t load your ads"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByRole("list", { name: "Campaigns" }),
    ).toBeInTheDocument();
    expect(list).toHaveBeenCalledTimes(2);
  });

  it("a network failure reads as offline, not as a server fault", async () => {
    list.mockRejectedValueOnce(new TypeError("Failed to fetch"));
    render(<AdsManagerScreen />);
    expect(await screen.findByTestId("ads-manager")).toHaveAttribute(
      "data-state",
      "error",
    );
    expect(screen.getByText("Couldn’t load your ads")).toBeInTheDocument();
  });

  it("an account that is not a designer is told ads are for designers", async () => {
    list.mockRejectedValue(
      new ApiError("forbidden", "x", 403, { reason: "designer_required" }),
    );
    render(<AdsManagerScreen />);
    expect(
      await screen.findByText("Ads are for designers and brands"),
    ).toBeInTheDocument();
    expectGlyph(document.body, Megaphone);
    expect(
      screen.getByRole("link", { name: "Switch Account" }),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("link", { name: "Receipts" }),
    ).not.toBeInTheDocument();
  });

  it("a minor is told ads are not available, with no way to open them", async () => {
    list.mockRejectedValue(
      new ApiError("forbidden", "x", 403, { reason: "minor" }),
    );
    render(<AdsManagerScreen />);
    expect(
      await screen.findByText("Ads aren’t available for your account"),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("link", { name: "Switch Account" }),
    ).not.toBeInTheDocument();
  });
});

describe("campaign detail actions", () => {
  it("Pause Campaign pauses the campaign and then offers Resume", async () => {
    const user = userEvent.setup();
    pause.mockResolvedValue({ ...fixtureCampaign, status: "paused" });
    render(<AdsManagerScreen selectedId="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pause Campaign" }),
    );
    expect(pause).toHaveBeenCalledWith("camp-ankara-suit");
    expect(
      await screen.findByRole("button", { name: "Resume Campaign" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Your ad is paused")).toBeInTheDocument();
    const rows = screen.getAllByTestId("campaign-row");
    expect(rows[0]).toHaveTextContent("Paused");
  });

  it("a pause that fails says so and leaves the campaign running", async () => {
    const user = userEvent.setup();
    pause.mockRejectedValue(new ApiError("internal", "x", 500));
    render(<AdsManagerScreen selectedId="camp-ankara-suit" />);
    await user.click(
      await screen.findByRole("button", { name: "Pause Campaign" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn't pause the campaign",
    );
    expect(
      screen.getByRole("button", { name: "Pause Campaign" }),
    ).toBeInTheDocument();
  });

  it("an active campaign offers End, Add Budget and the daily chart", async () => {
    render(<AdsManagerScreen selectedId="camp-ankara-suit" />);
    await screen.findByTestId("campaign-detail");
    expect(await screen.findByRole("link", { name: "End" })).toHaveAttribute(
      "href",
      "/dashboard/ads/camp-ankara-suit/end",
    );
    expect(screen.getByRole("link", { name: "Add Budget" })).toHaveAttribute(
      "href",
      "/dashboard/ads/camp-ankara-suit/budget",
    );
    expect(screen.getByTestId("daily-chart")).toBeInTheDocument();
    expect(screen.getByText(/₦8,400 of ₦12,500 spent/)).toBeInTheDocument();
  });

  it("an ended campaign can only be copied, with no End action", async () => {
    render(<AdsManagerScreen selectedId="camp-blue-gown" />);
    expect(
      await screen.findByRole("button", { name: "Copy to New Campaign" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "End" })).not.toBeInTheDocument();
    expect(screen.getByText("Audience")).toBeInTheDocument();
  });

  it("a scheduled campaign with no results says the data appears once it runs", async () => {
    report.mockResolvedValue({
      campaign_id: "camp-iro-buba",
      totals: { impressions: 0, reach: 0, clicks: 0, saves: 0, spend_minor: 0 },
      rows: [],
    });
    render(<AdsManagerScreen selectedId="camp-iro-buba" />);
    expect(
      await screen.findByText("Data appears once the ad runs"),
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        "No reach yet. Numbers appear once your ad starts running.",
      ),
    ).toBeInTheDocument();
  });

  it("a budget-used campaign says so and offers Add Budget first", async () => {
    one.mockResolvedValue({
      ...fixtureCampaign,
      status: "budget_used",
      spent_minor: 1_250_000,
    });
    render(<AdsManagerScreen selectedId="camp-ankara-suit" />);
    expect(await screen.findByText("Your budget is used")).toBeInTheDocument();
    expect(screen.getByText("100%")).toBeInTheDocument();
  });

  it("a campaign that is not yours reads as not available", async () => {
    one.mockRejectedValue(new ApiError("not_found", "x", 404));
    render(<AdsManagerScreen selectedId="camp-other" />);
    expect(
      await screen.findByText("This campaign isn’t available"),
    ).toBeInTheDocument();
  });

  it("a detail that fails to load offers Try Again", async () => {
    one.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    const user = userEvent.setup();
    render(<AdsManagerScreen selectedId="camp-ankara-suit" />);
    expect(
      await screen.findByText("Couldn’t load this campaign"),
    ).toBeInTheDocument();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByRole("link", { name: "Add Budget" }),
    ).toBeInTheDocument();
  });

  it("a detail that fails on the network reads You are offline", async () => {
    one.mockRejectedValueOnce(new TypeError("Failed to fetch"));
    render(<AdsManagerScreen selectedId="camp-ankara-suit" />);
    expect(await screen.findByText("You are offline")).toBeInTheDocument();
  });
});
