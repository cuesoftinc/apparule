// /reels/{id}: signed in it opens the player on that Reel; signed out it is
// the public permalink, which plays the Reel.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";

const replace = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ replace }) }));
const auth = vi.fn();
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => auth() }));
vi.mock("../../p/[id]/PostPermalink", () => ({
  PostPermalink: ({ postId }: { postId: string }) => <p>permalink {postId}</p>,
}));

import { SharedReel } from "./SharedReel";

beforeEach(() => {
  replace.mockReset();
});

describe("SharedReel", () => {
  it("opens the Reels player on the Reel for a signed-in viewer", () => {
    auth.mockReturnValue({ status: "signed_in" });
    render(<SharedReel reelId="r1" />);
    expect(replace).toHaveBeenCalledWith("/dashboard/reels?reel=r1");
  });

  it("plays it on the public permalink for a visitor", () => {
    auth.mockReturnValue({ status: "signed_out" });
    render(<SharedReel reelId="r1" />);
    expect(screen.getByText("permalink r1")).toBeInTheDocument();
    expect(replace).not.toHaveBeenCalled();
  });
});
