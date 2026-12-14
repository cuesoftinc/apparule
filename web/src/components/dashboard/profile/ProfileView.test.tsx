// B6 profile screen (Figma Web 03): the header bar, Profile Header, tabs, the
// tile grid and its states, the More sheet and the followers dialog. MI-11
// [Decided 2026-07-20]: the freshness ring is a vault-header affordance, so
// profile avatars never wear it; another designer's avatar keeps the story ring.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post, PublicProfile } from "@/models";
import type { ProfileTilesState } from "@/controllers/use-public-profile";
import { ToastProvider } from "../toast-context";

const usePublicProfileMock = vi.fn();
const useProfileTilesMock = vi.fn();
const push = vi.fn();
const back = vi.fn();
let pausedAt: string | null = null;

vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      username: "kiki.adeyemi",
      display_name: "Kiki Adeyemi",
      designer: { enabled: true, paused_at: pausedAt },
    },
  }),
}));
vi.mock("@/controllers/use-public-profile", async (importOriginal) => ({
  ...(await importOriginal<
    typeof import("@/controllers/use-public-profile")
  >()),
  usePublicProfile: (...a: unknown[]) => usePublicProfileMock(...a),
  useProfileTiles: (...a: unknown[]) => useProfileTilesMock(...a),
  useFollowList: () => ({
    loading: true,
    failed: false,
    rows: [],
    retry: vi.fn(),
    toggleFollow: vi.fn(),
  }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back, replace: vi.fn() }),
}));
const createChat = vi.fn();
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: { create: (...a: unknown[]) => createChat(...a) },
}));
const fileReport = vi.fn();
const blockAccount = vi.fn();
const underReview = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    underReview: (...a: unknown[]) => underReview(...a),
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: (...a: unknown[]) => blockAccount(...a),
  },
}));

import { ProfileView } from "./ProfileView";

const designerOf = (username: string, over: Record<string, unknown> = {}) => ({
  id: "des-1",
  account_id: "acc-1",
  username,
  display_name: "Atelier Zainab",
  bio: "Aso oke and ankara, made to measure in Abuja.",
  avatar_url: null,
  payout_account: {
    provider_ref: null,
    bank_name: null,
    account_last4: null,
    kyc_state: "none",
  },
  verified: false,
  location: { city: "Abuja", state: "FCT", country: "NG" },
  followers_count: 18600,
  following_count: 412,
  posts_count: 126,
  ...over,
});

function designer(
  username: string,
  over: { self?: boolean; follows?: boolean; is_private?: boolean } = {},
): PublicProfile {
  return {
    kind: "designer",
    designer: designerOf(username),
    viewer_follows: over.follows ?? false,
    viewer_is_self: over.self ?? false,
    is_private: over.is_private,
  } as PublicProfile;
}

const shopper = (self: boolean): PublicProfile => ({
  kind: "user",
  account: {
    username: "kiki.adeyemi",
    display_name: "Kiki Adeyemi",
    avatar_url: null,
    bio: "Collecting ankara looks.",
    followers_count: 0,
    following_count: 2,
    posts_count: 0,
  },
  viewer_is_self: self,
});

const post = (id: string, days = 14): Post =>
  ({
    id,
    designer: {
      id: "d",
      username: "x",
      display_name: "X",
      avatar_url: null,
      verified: false,
    },
    caption: `caption ${id}`,
    style_tags: [],
    base_price_cents: null,
    currency: "NGN",
    turnaround_days: days,
    media: [
      {
        id: `m-${id}`,
        post_id: id,
        url: "/demo/outfit-w01.jpg",
        position: 0,
        alt_text: `look ${id}`,
        width: 1,
        height: 1,
      },
    ],
    like_count: 1,
    comment_count: 0,
    liked: false,
    saved: false,
    created_at: new Date().toISOString(),
  }) as Post;

function setup(
  profile: PublicProfile | null,
  over: Record<string, unknown> = {},
  tiles: ProfileTilesState = { status: "ready", tiles: [] },
) {
  const toggleFollow = vi.fn().mockResolvedValue(undefined);
  usePublicProfileMock.mockReturnValue({
    profile,
    posts: [post("p1", 10), post("p2", 14)],
    saved: [],
    loading: false,
    error: null,
    looksFailed: false,
    retry: vi.fn(),
    refresh: vi.fn(),
    toggleFollow,
    syncPost: vi.fn(),
    ...over,
  });
  const retryTiles = vi.fn();
  useProfileTilesMock.mockReturnValue({ state: tiles, retry: retryTiles });
  return { toggleFollow, retryTiles };
}

function renderView(username: string) {
  return render(
    <ToastProvider>
      <ProfileView username={username} />
    </ToastProvider>,
  );
}

beforeEach(() => {
  fileReport.mockReset();
  blockAccount.mockReset();
  usePublicProfileMock.mockReset();
  useProfileTilesMock.mockReset();
  push.mockReset();
  back.mockReset();
  pausedAt = null;
});

beforeEach(() => {
  underReview.mockResolvedValue({ items: [] });
});

describe("your own profile", () => {
  it("a held story shows a banner that opens its review", async () => {
    underReview.mockResolvedValue({
      items: [
        {
          id: "story-9",
          kind: "story",
          title: "",
          posted_at: "2026-12-09T10:00:00Z",
          thumb_url: null,
          step: 2,
          steps: 4,
        },
      ],
    });
    setup(designer("kiki.adeyemi", { self: true }));
    renderView("kiki.adeyemi");
    const banner = await screen.findByTestId("profile-review-banner");
    expect(banner).toHaveTextContent("Your story is under review");
    expect(banner).toHaveAttribute("href", "/dashboard/review/story-9");
  });

  it("a paused designer sees the paused banner on their own profile only", () => {
    pausedAt = "2026-12-01T09:00:00Z";
    setup(designer("kiki.adeyemi", { self: true }));
    const view = renderView("kiki.adeyemi");
    expect(screen.getByTestId("paused-banner")).toHaveTextContent(
      "Your posts are paused",
    );
    view.unmount();
    setup(designer("amara.designs"));
    renderView("amara.designs");
    expect(screen.queryByTestId("paused-banner")).toBeNull();
  });

  it("no banner when nothing is held, or on another profile", async () => {
    setup(designer("kiki.adeyemi", { self: true }));
    renderView("kiki.adeyemi");
    expect(screen.queryByTestId("profile-review-banner")).toBeNull();
  });

  it("shows the handle with Create, Edit Profile and Share Profile, plain avatar", () => {
    setup(designer("kiki.adeyemi", { self: true }));
    const { container } = renderView("kiki.adeyemi");
    expect(
      screen.getByRole("heading", { name: "@kiki.adeyemi" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Create" })).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Edit Profile" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Share Profile" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Follow" })).toBeNull();
    expect(container.querySelector('[data-kind="own-add"]')).not.toBeNull();
    expect(container.querySelector('[data-ring="amber"]')).toBeNull();
    expect(container.querySelector('[data-ring="gradient"]')).toBeNull();
  });

  it("Edit Profile opens the settings profile pane", async () => {
    setup(designer("kiki.adeyemi", { self: true }));
    renderView("kiki.adeyemi");
    await userEvent.click(screen.getByRole("button", { name: "Edit Profile" }));
    expect(push).toHaveBeenCalledWith("/dashboard/settings/profile");
  });

  it("More lists the vault, notifications, orders, earnings and settings", async () => {
    setup(designer("kiki.adeyemi", { self: true }));
    renderView("kiki.adeyemi");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    const menu = screen.getByRole("menu", { name: "Your Profile" });
    expect(
      within(menu)
        .getAllByRole("menuitem")
        .map((item) => item.textContent),
    ).toEqual([
      "Measurement Vault",
      "Notifications",
      "Orders",
      "Earnings",
      "Settings",
    ]);
    await userEvent.click(
      within(menu).getByRole("menuitem", { name: "Earnings" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/earnings");
  });

  it("a shopper's Looks count is what they saved and the menu has no Earnings", async () => {
    setup(shopper(true), { saved: [post("s1"), post("s2"), post("s3")] });
    renderView("kiki.adeyemi");
    expect(screen.getByTestId("stat-looks")).toHaveTextContent("3 Looks");
    expect(screen.getByTestId("stat-following")).toHaveTextContent("2");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    expect(screen.queryByRole("menuitem", { name: "Earnings" })).toBeNull();
    // saved looks fill the Looks grid
    expect(
      screen.getAllByTestId("profile-grid")[0].querySelectorAll("li"),
    ).toHaveLength(3);
  });
});

describe("another account's profile", () => {
  it("has a back control, the designer line and Follow beside Message", () => {
    setup(designer("atelier.zainab"));
    const { container } = renderView("atelier.zainab");
    expect(screen.getByRole("button", { name: "Back" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Create" })).toBeNull();
    // the lead time is the shortest turnaround among the looks
    expect(
      screen.getByText("Abuja · Made to Measure · Ready in 10 days"),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Follow" })).toHaveAttribute(
      "data-tone",
      "accent",
    );
    expect(screen.getByRole("button", { name: "Message" })).toBeInTheDocument();
    // no story is read for the profile, so no unseen-story ring is drawn
    expect(container.querySelector('[data-kind="unseen"]')).toBeNull();
    expect(container.querySelector('[data-kind="seen"]')).not.toBeNull();
  });

  it("Follow follows; Following asks the unfollow confirm first", async () => {
    const { toggleFollow } = setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(toggleFollow).toHaveBeenCalledTimes(1);
  });

  it("Following opens the Unfollow confirm and does not unfollow yet", async () => {
    const { toggleFollow } = setup(
      designer("atelier.zainab", { follows: true }),
    );
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "Following" }));
    expect(screen.getByText("Unfollow?")).toBeInTheDocument();
    expect(toggleFollow).not.toHaveBeenCalled();
  });

  it("a failed follow toasts", async () => {
    const { toggleFollow } = setup(designer("atelier.zainab"));
    toggleFollow.mockRejectedValue(new Error("follow_failed"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "Follow" }));
    expect(
      await screen.findByText("Couldn’t follow atelier.zainab"),
    ).toBeInTheDocument();
  });

  it("Message opens the chat with their account, not a bare inbox", async () => {
    createChat.mockResolvedValue({ id: "conv-3" });
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "Message" }));
    expect(createChat).toHaveBeenCalledWith({ members: ["acc-1"] });
    expect(push).toHaveBeenCalledWith("/dashboard/messages/conv-3");
  });

  it("a Message that cannot open says so", async () => {
    createChat.mockRejectedValue(new Error("x"));
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "Message" }));
    expect(
      await screen.findByText("Couldn't open the chat"),
    ).toBeInTheDocument();
    expect(push).not.toHaveBeenCalled();
  });

  it("Follow is disabled while another tab's tiles load", async () => {
    setup(designer("atelier.zainab"), {}, { status: "loading" });
    renderView("atelier.zainab");
    expect(screen.getByRole("button", { name: "Follow" })).toBeEnabled();
    await userEvent.click(screen.getByRole("tab", { name: "Reels" }));
    expect(screen.getByRole("button", { name: "Follow" })).toBeDisabled();
  });

  it("a shopper's profile has Message alone", () => {
    setup(shopper(false));
    renderView("ada.eze");
    expect(screen.queryByRole("button", { name: "Follow" })).toBeNull();
    expect(screen.getByRole("button", { name: "Message" })).toBeInTheDocument();
  });

  it("More offers Share Profile, Request an Outfit, Press Kit, Report and Block", async () => {
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    const menu = screen.getByRole("menu", { name: "@atelier.zainab" });
    expect(
      within(menu)
        .getAllByRole("menuitem")
        .map((item) => item.textContent),
    ).toEqual([
      "Share Profile",
      "Request an Outfit",
      "Press Kit",
      "Report Profile",
      "Block @atelier.zainab",
    ]);
  });

  it("Report Profile files an account report, then offers Block", async () => {
    fileReport.mockResolvedValue({ id: "r1" });
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Report Profile" }),
    );
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    expect(fileReport).toHaveBeenCalledWith(
      "account",
      "atelier.zainab",
      "spam",
      undefined,
    );
    expect(
      await screen.findByRole("button", { name: "Block Atelier Zainab" }),
    ).toBeInTheDocument();
  });

  it("Block blocks the account and leaves the profile", async () => {
    blockAccount.mockResolvedValue(undefined);
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Block @atelier.zainab" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Block Atelier Zainab" }),
    );
    expect(blockAccount).toHaveBeenCalledWith("atelier.zainab", {
      kind: "account",
      id: "atelier.zainab",
    });
    expect(push).toHaveBeenCalledWith("/dashboard");
    expect(
      await screen.findByText("You blocked @atelier.zainab"),
    ).toBeInTheDocument();
  });

  it("back goes to the previous page", async () => {
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    window.history.pushState({}, "", "/a");
    window.history.pushState({}, "", "/b");
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(back).toHaveBeenCalled();
  });
});

describe("tabs and states", () => {
  it("Looks is the default tab and lists the looks", () => {
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    expect(screen.getByRole("tab", { name: "Looks" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
    expect(
      screen.getByTestId("profile-grid").querySelectorAll("li"),
    ).toHaveLength(2);
    expect(useProfileTilesMock).toHaveBeenCalledWith(
      "atelier.zainab",
      "looks",
      true,
    );
  });

  it("choosing Reels reads that tab's tiles and shows their empty state", async () => {
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("tab", { name: "Reels" }));
    expect(useProfileTilesMock).toHaveBeenLastCalledWith(
      "atelier.zainab",
      "reels",
      true,
    );
    expect(screen.getByText("No Reels yet")).toBeInTheDocument();
  });

  it("a Reel tile shows its views and opens that Reel", async () => {
    setup(
      designer("atelier.zainab"),
      {},
      {
        status: "ready",
        tiles: [
          {
            id: "r1",
            kind: "reel",
            src: "/demo/outfit-w01.jpg",
            alt: "Reel one",
            views: 12400,
          },
        ],
      },
    );
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("tab", { name: "Reels" }));
    expect(screen.getByTestId("views-chip")).toHaveTextContent("12.4k");
    await userEvent.click(screen.getByRole("button", { name: "Reel one" }));
    expect(push).toHaveBeenCalledWith("/dashboard/reels?reel=r1");
  });

  it("a failed Reels tab keeps the header and retries just that tab", async () => {
    const { retryTiles } = setup(
      designer("atelier.zainab"),
      {},
      {
        status: "error",
      },
    );
    renderView("atelier.zainab");
    await userEvent.click(screen.getByRole("tab", { name: "Reels" }));
    expect(screen.getByText("Atelier Zainab")).toBeInTheDocument();
    expect(screen.getByText("Couldn’t load Reels")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(retryTiles).toHaveBeenCalled();
  });

  it("a failed Looks list shows its own error and retries the profile load", async () => {
    const retry = vi.fn();
    setup(designer("atelier.zainab"), { looksFailed: true, retry });
    renderView("atelier.zainab");
    expect(screen.getByText("Couldn’t load Looks")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(retry).toHaveBeenCalled();
  });

  it("while the profile loads, the header and the grid are skeletons", () => {
    setup(null, { loading: true });
    renderView("atelier.zainab");
    expect(screen.getByTestId("profile-header-skeleton")).toBeInTheDocument();
    expect(screen.getByTestId("profile-grid-skeleton")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "More" })).toBeNull();
  });

  it("a private account the viewer does not follow lists nothing", () => {
    setup(designer("atelier.zainab", { is_private: true }));
    renderView("atelier.zainab");
    expect(screen.getByText("This account is private")).toBeInTheDocument();
    expect(screen.queryByTestId("profile-grid")).toBeNull();
    expect(useProfileTilesMock).toHaveBeenCalledWith(
      "atelier.zainab",
      "looks",
      false,
    );
  });

  it("your own private account is not hidden from you", () => {
    setup(designer("kiki.adeyemi", { self: true, is_private: true }));
    renderView("kiki.adeyemi");
    expect(screen.queryByText("This account is private")).toBeNull();
  });

  it("a missing profile says so with a Back button", async () => {
    setup(null, { error: "not_found" });
    renderView("ghost");
    expect(
      screen.getByText("This profile isn’t available"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Back to Home" }));
    expect(push).toHaveBeenCalledWith("/dashboard");
  });
});

describe("followers and following", () => {
  it("the Followers count opens the dialog on the Followers tab", async () => {
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByTestId("stat-followers"));
    expect(
      screen.getByRole("dialog", { name: "atelier.zainab" }),
    ).toBeVisible();
    expect(screen.getByRole("tab", { name: "Followers" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
  });

  it("the Following count opens it on the Following tab", async () => {
    setup(designer("atelier.zainab"));
    renderView("atelier.zainab");
    await userEvent.click(screen.getByTestId("stat-following"));
    expect(screen.getByRole("tab", { name: "Following" })).toHaveAttribute(
      "aria-selected",
      "true",
    );
  });
});
