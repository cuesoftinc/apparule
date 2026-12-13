// B2 Discover with the real controller: a category chip is sent to
// GET /explore and the grid shows what the server answers (R120).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post } from "@/models";

const explore = vi.fn();
vi.mock("@/models/repositories/feed-repo", () => ({
  feedRepo: { explore: (...a: unknown[]) => explore(...a) },
}));
vi.mock("@/controllers/use-live-board", () => ({
  useLiveBoard: () => ({ tiles: [], loading: false }),
}));
vi.mock("@/controllers/use-discover-reels", () => ({
  useDiscoverReels: () => ({
    reels: [],
    loading: false,
    error: false,
    retry: vi.fn(),
  }),
}));
vi.mock("@/controllers/use-capabilities", () => ({
  useCapability: () => true,
}));
vi.mock("@/controllers/use-fx-rates", () => ({ useFxRates: () => null }));
vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => "NGN",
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
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));
vi.mock("../post/PostDialog", () => ({ PostDialog: () => null }));

import { ExploreView } from "./ExploreView";
import { ToastProvider } from "../toast-context";

const post = (id: string, tags: string[]): Post => ({
  id,
  designer: {
    id: "d",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
    verified: false,
    city: "Lagos",
  },
  caption: "A look",
  style_tags: tags,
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
  like_count: 3,
  comment_count: 1,
  liked: false,
  saved: false,
  created_at: "2026-12-01T10:00:00Z",
});

const WOMEN = post("w1", ["women", "dress"]);
const MEN = post("m1", ["men", "agbada"]);
const UNISEX = post("u1", ["unisex", "ankara"]);

/** The server's answer for a category: the posts it keeps. */
function serverAnswer(filters: { category?: string }) {
  const kept =
    filters.category === "men"
      ? [MEN, UNISEX]
      : filters.category === "women"
        ? [WOMEN, UNISEX]
        : [WOMEN, MEN, UNISEX];
  return Promise.resolve({ items: kept, next_cursor: null });
}

beforeEach(() => {
  explore.mockReset();
  explore.mockImplementation((filters: { category?: string }) =>
    serverAnswer(filters),
  );
});

describe("Discover category chips", () => {
  it("picking Men sends category=men and shows the server's men posts", async () => {
    render(
      <ToastProvider>
        <ExploreView />
      </ToastProvider>,
    );
    await screen.findByRole("button", { name: "Look w1" });
    await userEvent.click(screen.getByRole("button", { name: "Men" }));
    await waitFor(() =>
      expect(explore).toHaveBeenLastCalledWith(
        expect.objectContaining({ category: "men" }),
      ),
    );
    const grid = await screen.findByTestId("looks-grid");
    await waitFor(() =>
      expect(
        within(grid).queryByRole("button", { name: "Look w1" }),
      ).not.toBeInTheDocument(),
    );
    expect(
      within(grid).getByRole("button", { name: "Look m1" }),
    ).toBeInTheDocument();
    expect(
      within(grid).getByRole("button", { name: "Look u1" }),
    ).toBeInTheDocument();
  });

  it("All and the Aso Oke chip send no category and aso_oke", async () => {
    render(
      <ToastProvider>
        <ExploreView />
      </ToastProvider>,
    );
    await screen.findByRole("button", { name: "Look w1" });
    await userEvent.click(screen.getByRole("button", { name: "Aso Oke" }));
    await waitFor(() =>
      expect(explore).toHaveBeenLastCalledWith(
        expect.objectContaining({ category: "aso_oke" }),
      ),
    );
    await userEvent.click(screen.getByRole("button", { name: "All" }));
    await waitFor(() => {
      const last = explore.mock.calls.at(-1)![0] as { category?: string };
      expect(last.category).toBeUndefined();
    });
  });
});
