// A profile as a signed-out visitor reads it from a shared /u/{username} link:
// the header and the looks anyone may read, Sign In to Follow, and no action
// that needs an account.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const usePublicProfileMock = vi.fn();
const push = vi.fn();
vi.mock("@/controllers/use-public-profile", async (importOriginal) => ({
  ...(await importOriginal<
    typeof import("@/controllers/use-public-profile")
  >()),
  usePublicProfile: (...a: unknown[]) => usePublicProfileMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { VisitorProfile } from "./VisitorProfile";

const loaded = (profile: unknown, over: Record<string, unknown> = {}) => ({
  profile,
  posts: [],
  loading: false,
  error: null,
  looksFailed: false,
  retry: vi.fn(),
  looksMore: undefined,
  ...over,
});

const designer = {
  kind: "designer",
  viewer_follows: false,
  viewer_is_self: false,
  designer: {
    id: "des-1",
    account_id: "acc-1",
    username: "zainab",
    display_name: "Atelier Zainab",
    bio: "Aso oke and ankara, made to measure in Abuja.",
    avatar_url: null,
    verified: false,
    location: { city: "Abuja", state: "", country: "NG" },
    followers_count: 18600,
    following_count: 412,
    posts_count: 0,
  },
};

beforeEach(() => vi.clearAllMocks());

describe("VisitorProfile", () => {
  it("shows the designer and offers Sign In to Follow, never Follow or Message", async () => {
    usePublicProfileMock.mockReturnValue(loaded(designer));
    render(<VisitorProfile username="zainab" />);
    expect(screen.getByText("Atelier Zainab")).toBeTruthy();
    expect(
      screen.getByText("Aso oke and ankara, made to measure in Abuja."),
    ).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Follow" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Message" })).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Sign In to Follow" }),
    );
    expect(push).toHaveBeenCalledWith("/signin");
  });

  it("keeps a private account's looks private", () => {
    usePublicProfileMock.mockReturnValue(
      loaded({ ...designer, is_private: true }),
    );
    render(<VisitorProfile username="zainab" />);
    expect(screen.getByText("Atelier Zainab")).toBeTruthy();
    expect(screen.getByText(/private/i)).toBeTruthy();
  });

  it("says a hidden profile is unavailable", () => {
    usePublicProfileMock.mockReturnValue(loaded(null, { error: "not_found" }));
    render(<VisitorProfile username="gone.away" />);
    expect(screen.getByText("This profile isn’t available")).toBeTruthy();
  });
});
