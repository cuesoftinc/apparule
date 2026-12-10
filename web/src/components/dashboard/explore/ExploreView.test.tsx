// B2 Discover: screen-state parity with the Figma frames: default (chips,
// Runways and Events, Looks), search results (Designers above Looks, per-
// section empty copy), loading, offline error, Near Me, Recent Searches and
// the Filters card (D93).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post, UserSummary } from "@/models";
import { DEFAULT_FILTERS } from "@/lib/discover-filters";
import { aspectOf, columnsOf } from "@/components/ui/test-layout";

const exploreMock = vi.fn();
vi.mock("@/controllers/use-explore", () => ({
  useExplore: () => exploreMock(),
}));
const liveMock = vi.fn();
vi.mock("@/controllers/use-live-board", () => ({
  useLiveBoard: () => liveMock(),
}));
const reelsMock = vi.fn();
vi.mock("@/controllers/use-discover-reels", () => ({
  useDiscoverReels: (...a: unknown[]) => reelsMock(...a),
}));
vi.mock("@/controllers/use-capabilities", () => ({
  useCapability: () => true,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      username: "kiki.adeyemi",
      avatar_url: null,
      profile_location: { city: "Lagos", state: "Lagos", country: "NG" },
    },
  }),
}));
const fx = vi.hoisted(() => ({
  table: null as import("@/models/entities/fx").FxTable | null,
}));
vi.mock("@/controllers/use-fx-rates", () => ({ useFxRates: () => fx.table }));
vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => "NGN",
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));
vi.mock("../post/PostDialog", () => ({
  PostDialog: ({ postId }: { postId: string | null }) =>
    postId ? <div role="dialog">Post {postId}</div> : null,
}));

import { ExploreView } from "./ExploreView";
import { ToastProvider } from "../toast-context";
import { readFxTable } from "@/models/entities/fx";
import { MOCK_FX_RATES } from "@/mocks/fx-rates";

fx.table = readFxTable(MOCK_FX_RATES);

const post = (id: string, city = "Lagos"): Post => ({
  id,
  designer: {
    id: "d",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
    verified: false,
    city,
  },
  caption: "Ankara gown",
  style_tags: ["ankara"],
  base_price_cents: 4_500_000,
  currency: "NGN",
  turnaround_days: 7,
  media: [
    {
      id: "m",
      post_id: id,
      url: "/demo/outfit-w00.jpg",
      position: 0,
      alt_text: `Look ${id}`,
      width: 1,
      height: 1,
    },
  ],
  like_count: 3800,
  comment_count: 214,
  liked: false,
  saved: false,
  created_at: "2026-12-01T10:00:00Z",
});

const designer: UserSummary = {
  username: "zainab",
  display_name: "Atelier Zainab",
  avatar_url: null,
  verified: false,
  is_designer: true,
  meta: "Ankara and aso oke",
  city: "Abuja",
  viewer_follows: false,
};

const base = {
  posts: [post("p1"), post("p2", "Abuja")],
  loading: false,
  loadingMore: false,
  error: null,
  caughtUp: true,
  reload: vi.fn(),
  loadMore: vi.fn(),
  syncPost: vi.fn(),
  query: "",
  setQuery: vi.fn(),
  submitted: null,
  submit: vi.fn(),
  clearSearch: vi.fn(),
  recent: [],
  rememberDesigner: vi.fn(),
  filters: DEFAULT_FILTERS,
  setFilters: vi.fn(),
  designers: [] as UserSummary[],
  designersLoading: false,
  toggleDesignerFollow: vi.fn().mockResolvedValue(undefined),
};

const tiles = [
  {
    kind: "live",
    stream: {
      id: "l1",
      host: {
        id: "h",
        username: "zainab",
        display_name: "Atelier Zainab",
        avatar_url: null,
      },
      title: "Ankara Fittings Live",
      status: "live",
      viewers: 1200,
    },
  },
  {
    kind: "upcoming",
    stream: {
      id: "l2",
      host: {
        id: "h2",
        username: "ade",
        display_name: "Ade Couture",
        avatar_url: null,
      },
      title: "Lagos Runway Preview",
      status: "scheduled",
      scheduled_at: "2026-12-05T18:00:00Z",
    },
  },
];

function show() {
  return render(
    <ToastProvider>
      <ExploreView />
    </ToastProvider>,
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  exploreMock.mockReturnValue(base);
  liveMock.mockReturnValue({ tiles, loading: false });
  reelsMock.mockReturnValue({
    reels: [],
    loading: false,
    error: false,
    retry: vi.fn(),
  });
});

describe("default", () => {
  it("draws the chip row, Runways and Events and Looks for You", () => {
    show();
    const chips = screen.getByRole("group", { name: "Filters" });
    expect(
      within(chips)
        .getAllByRole("button")
        .map((b) => b.textContent),
    ).toEqual([
      "Fits You",
      "All",
      "Women",
      "Men",
      "Ankara",
      "Aso Oke",
      "Lagos",
    ]);
    expect(
      within(chips).getByRole("button", { name: "Fits You" }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(
      screen.getByRole("heading", { name: "Runways and Events" }),
    ).toBeInTheDocument();
    expect(screen.getAllByTestId("live-tile")).toHaveLength(2);
    expect(
      screen.getByRole("heading", { name: "Looks for You" }),
    ).toBeInTheDocument();
    expect(
      screen.getByTestId("looks-grid").querySelectorAll("li"),
    ).toHaveLength(2);
  });

  it("a tile opens the post dialog and shows its counts on hover", async () => {
    show();
    const tile = screen.getByRole("button", { name: "Look p1" });
    expect(within(tile).getByText("3.8k")).toBeInTheDocument();
    expect(within(tile).getByText("214")).toBeInTheDocument();
    await userEvent.click(tile);
    expect(screen.getByRole("dialog")).toHaveTextContent("Post p1");
  });

  it("a chip tap hands the next filters to the controller", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Ankara" }));
    expect(base.setFilters).toHaveBeenCalledWith(
      expect.objectContaining({ category: "ankara", fitsYou: false }),
    );
  });

  it("the city chip becomes Near Me and retitles the grid", () => {
    exploreMock.mockReturnValue({
      ...base,
      filters: { ...DEFAULT_FILTERS, fitsYou: false, nearMe: true },
    });
    show();
    expect(screen.getByRole("button", { name: "Near Me" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(
      screen.getByRole("heading", { name: "Looks Near You · Lagos" }),
    ).toBeInTheDocument();
  });

  it("leaves the Runways section out when the board is empty", () => {
    liveMock.mockReturnValue({ tiles: [], loading: false });
    show();
    expect(
      screen.queryByRole("heading", { name: "Runways and Events" }),
    ).toBeNull();
  });
});

describe("states", () => {
  it("loading draws skeleton tiles under both headings", () => {
    exploreMock.mockReturnValue({ ...base, posts: [], loading: true });
    liveMock.mockReturnValue({ tiles: [], loading: true });
    show();
    expect(screen.getByTestId("looks-loading")).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(
      screen.getByRole("heading", { name: "Runways and Events" }),
    ).toBeInTheDocument();
  });

  it("the loading grid is the loaded grid: its columns, tile shape and whole rows (R35)", () => {
    exploreMock.mockReturnValue({ ...base, posts: [], loading: true });
    liveMock.mockReturnValue({ tiles: [], loading: true });
    const loading = show();
    const skeleton = screen.getByTestId("looks-loading");
    const skeletonColumns = columnsOf(skeleton);
    const skeletonTile = skeleton.querySelectorAll("li");
    const skeletonAspect = aspectOf(skeletonTile[0]!);
    const skeletonLive = screen
      .getByRole("list", { name: "Runways and events" })
      .querySelector("[data-kind=media]")!
      .className.split(" ")
      .filter((c) => /^(h|w)-\[/.test(c))
      .sort();
    loading.unmount();

    exploreMock.mockReturnValue({ ...base });
    liveMock.mockReturnValue({ tiles, loading: false });
    show();
    const grid = screen.getByTestId("looks-grid");
    const liveTile = screen.getAllByTestId("live-tile")[0]!;
    expect(skeletonColumns.length).toBeGreaterThan(0);
    expect(skeletonColumns).toEqual(columnsOf(grid));
    expect(skeletonAspect).toBe("aspect-[129.667/172]");
    expect(aspectOf(grid.querySelector("li"))).toBe(skeletonAspect);
    // whole rows at 3 columns and at 4
    expect(skeletonTile.length % 12).toBe(0);
    expect(skeletonLive.length).toBeGreaterThan(0);
    expect(
      liveTile.className
        .split(" ")
        .filter((c) => /^(h|w)-\[/.test(c))
        .sort(),
    ).toEqual(skeletonLive);
  });

  it("offline error keeps the search field and offers Try Again", async () => {
    Object.defineProperty(window.navigator, "onLine", {
      value: false,
      configurable: true,
    });
    exploreMock.mockReturnValue({ ...base, posts: [], error: "network" });
    show();
    expect(
      screen.getByRole("heading", { name: "You are offline" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Couldn't load this. Try again in a moment."),
    ).toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Filters" })).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(base.reload).toHaveBeenCalled();
    Object.defineProperty(window.navigator, "onLine", {
      value: true,
      configurable: true,
    });
  });

  it("an error while online names the screen instead", () => {
    exploreMock.mockReturnValue({ ...base, posts: [], error: "500" });
    show();
    expect(
      screen.getByRole("heading", { name: "Couldn't load Discover" }),
    ).toBeInTheDocument();
  });
});

describe("search results", () => {
  it("Designers sit above Looks and Follow morphs", async () => {
    exploreMock.mockReturnValue({
      ...base,
      query: "ankara",
      submitted: "ankara",
      designers: [designer],
    });
    show();
    const headings = screen
      .getAllByRole("heading", { level: 2 })
      .map((h) => h.textContent);
    expect(headings.indexOf("Designers")).toBeLessThan(
      headings.indexOf("Looks"),
    );
    expect(
      screen.queryByRole("heading", { name: "Runways and Events" }),
    ).toBeNull();
    expect(screen.getByText("Abuja · Ankara and aso oke")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(base.toggleDesignerFollow).toHaveBeenCalledWith(designer);
  });

  it("See All reveals designers past the first three", async () => {
    const many = Array.from({ length: 5 }, (_, i) => ({
      ...designer,
      username: `d${i}`,
      display_name: `Designer ${i}`,
    }));
    exploreMock.mockReturnValue({
      ...base,
      query: "d",
      submitted: "d",
      designers: many,
    });
    show();
    expect(screen.queryByText("Designer 4")).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: /See All/ }));
    expect(screen.getByText("Designer 4")).toBeInTheDocument();
  });

  it("no match: each section says so in its own words", () => {
    exploreMock.mockReturnValue({
      ...base,
      posts: [],
      query: "zebra lace",
      submitted: "zebra lace",
    });
    show();
    expect(
      screen.getByText("No designers match “zebra lace”."),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: "No looks match “zebra lace”" }),
    ).toBeInTheDocument();
    expect(
      screen.getByText("Try a style, a fabric or a city."),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Clear search" }),
    ).toBeInTheDocument();
  });
});

describe("search field", () => {
  it("opens Recent Searches on focus with a row per term and runs one", async () => {
    exploreMock.mockReturnValue({
      ...base,
      recent: [
        { term: "Ankara gowns", kind: "search" },
        { term: "Kola Studio", kind: "designer" },
        { term: "Lagos designers", kind: "place" },
      ],
    });
    show();
    expect(
      screen.queryByRole("navigation", { name: "Recent searches" }),
    ).toBeNull();
    await userEvent.click(
      screen.getByRole("textbox", { name: /search designers/i }),
    );
    const list = screen.getByRole("navigation", { name: "Recent searches" });
    expect(within(list).getByText("Recent Searches")).toBeInTheDocument();
    expect(within(list).getAllByRole("button")).toHaveLength(3);
    await userEvent.click(
      within(list).getByRole("button", { name: "Kola Studio" }),
    );
    expect(base.submit).toHaveBeenCalledWith("Kola Studio");
  });

  it("Escape closes the card", async () => {
    exploreMock.mockReturnValue({
      ...base,
      recent: [{ term: "Ankara gowns", kind: "search" }],
    });
    show();
    await userEvent.click(
      screen.getByRole("textbox", { name: /search designers/i }),
    );
    await userEvent.keyboard("{Escape}");
    expect(
      screen.queryByRole("navigation", { name: "Recent searches" }),
    ).toBeNull();
  });
});

describe("Filters card", () => {
  it("opens from the field's control with every section, Reset and Show Results", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Filters" }));
    const dialog = screen.getByRole("dialog", { name: "Filters" });
    for (const name of ["Category", "Price", "City", "Sort By"]) {
      expect(within(dialog).getByRole("heading", { name })).toBeInTheDocument();
    }
    expect(
      within(dialog).getByRole("switch", { name: "Fits You" }),
    ).toBeChecked();
    expect(
      within(dialog).getByRole("button", { name: "Under ₦25,000" }),
    ).toBeInTheDocument();
    expect(
      within(dialog).getByRole("button", { name: "₦25,000 to ₦100,000" }),
    ).toBeInTheDocument();
    expect(
      within(dialog).getByRole("button", { name: "Over ₦100,000" }),
    ).toBeInTheDocument();
    for (const sort of [
      "Best Match",
      "Newest",
      "Most Liked",
      "Price: Low to High",
      "Price: High to Low",
    ]) {
      expect(
        within(dialog).getByRole("button", { name: sort }),
      ).toBeInTheDocument();
    }
  });

  it("edits stay a draft until Show Results, which applies them", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Filters" }));
    const dialog = screen.getByRole("dialog", { name: "Filters" });
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Newest" }),
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Abuja" }),
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "British Pound" }),
    );
    expect(base.setFilters).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Show Results" }),
    );
    expect(base.setFilters).toHaveBeenCalledWith(
      expect.objectContaining({
        sort: "newest",
        city: "Abuja",
        currency: "GBP",
      }),
    );
    expect(screen.queryByRole("dialog", { name: "Filters" })).toBeNull();
  });

  it("Reset puts the draft back to the defaults", async () => {
    exploreMock.mockReturnValue({
      ...base,
      filters: { ...DEFAULT_FILTERS, sort: "newest", band: "mid" },
    });
    show();
    await userEvent.click(screen.getByRole("button", { name: "Filters" }));
    const dialog = screen.getByRole("dialog", { name: "Filters" });
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Reset" }),
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Show Results" }),
    );
    // The defaults, with the band read in the viewer's own currency.
    expect(base.setFilters).toHaveBeenCalledWith({
      ...DEFAULT_FILTERS,
      currency: "NGN",
    });
  });

  it("offers the currencies the API's rates price", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Filters" }));
    const dialog = screen.getByRole("dialog", { name: "Filters" });
    const currencies = within(dialog).getByRole("group", { name: "Currency" });
    expect(within(currencies).getAllByRole("button")).toHaveLength(
      Object.keys(fx.table!.perUnit).length,
    );
    expect(
      within(currencies).getByRole("button", { name: "Japanese Yen" }),
    ).toBeInTheDocument();
  });

  it("draws no price row before the API's rates are known", async () => {
    const known = fx.table;
    fx.table = null;
    try {
      show();
      await userEvent.click(screen.getByRole("button", { name: "Filters" }));
      const dialog = screen.getByRole("dialog", { name: "Filters" });
      expect(
        within(dialog).queryByRole("heading", { name: "Price" }),
      ).toBeNull();
      expect(
        within(dialog).queryByRole("group", { name: "Currency" }),
      ).toBeNull();
    } finally {
      fx.table = known;
    }
  });

  it("marks the Filters control when the card narrows or reorders the grid", () => {
    exploreMock.mockReturnValue({
      ...base,
      filters: { ...DEFAULT_FILTERS, sort: "mostLiked" },
    });
    show();
    expect(screen.getByTestId("filters-dot")).toBeInTheDocument();
  });
});

describe("search scopes", () => {
  const searching = {
    ...base,
    query: "ankara",
    submitted: "ankara",
    designers: [designer],
  };

  it("swaps the category chips for Top, Looks, Designers, Reels and Live", () => {
    exploreMock.mockReturnValue(searching);
    show();
    const chips = within(screen.getByTestId("scope-chips"))
      .getAllByRole("button")
      .map((b) => b.textContent);
    expect(chips).toEqual(["Top", "Looks", "Designers", "Reels", "Live"]);
    expect(screen.queryByRole("button", { name: "All" })).toBeNull();
  });

  it("Looks shows the looks alone and Designers the designers alone", async () => {
    exploreMock.mockReturnValue(searching);
    show();
    await userEvent.click(screen.getByRole("button", { name: "Looks" }));
    expect(screen.queryByTestId("designer-results")).toBeNull();
    expect(screen.getByTestId("looks-grid")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Designers" }));
    expect(screen.getByTestId("designer-results")).toBeInTheDocument();
    expect(screen.queryByTestId("looks-grid")).toBeNull();
  });

  it("Reels shows the matching reels as 3:4 tiles", async () => {
    exploreMock.mockReturnValue(searching);
    reelsMock.mockReturnValue({
      reels: [
        {
          id: "r1",
          caption: "Ankara midi gown",
          designer: { display_name: "Amara Designs" },
          playback: { poster_url: "/demo/outfit-w00.jpg" },
          view_count: 1200,
        },
      ],
      loading: false,
      error: false,
      retry: vi.fn(),
    });
    show();
    await userEvent.click(screen.getByRole("button", { name: "Reels" }));
    expect(reelsMock).toHaveBeenLastCalledWith("ankara", true);
    expect(
      within(screen.getByTestId("reel-results")).getAllByRole("button"),
    ).toHaveLength(1);
  });

  it("Reels with no match says so and offers Clear Search", async () => {
    exploreMock.mockReturnValue(searching);
    show();
    await userEvent.click(screen.getByRole("button", { name: "Reels" }));
    expect(screen.getByText("No results found")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Clear Search" }));
    expect(base.clearSearch).toHaveBeenCalled();
  });

  it("Live keeps only the streams matching the words", async () => {
    exploreMock.mockReturnValue({ ...searching, submitted: "ankara" });
    show();
    await userEvent.click(screen.getByRole("button", { name: "Live" }));
    const list = screen.getByTestId("live-results");
    expect(within(list).getAllByRole("listitem")).toHaveLength(1);
    expect(within(list).getByText("Ankara Fittings Live")).toBeInTheDocument();
  });
});
