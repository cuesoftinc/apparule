import { expectGlyph } from "@/components/ui/test-glyph";
import { Lock } from "@/components/icons";
import { stubIntersection } from "@/components/ui/test-intersection";
import { afterEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ProfileTileData } from "@/models";
import { ProfileGrid, type ProfileGridProps } from "./ProfileGrid";

const tile = (id: string, extra: Partial<ProfileTileData> = {}) =>
  ({
    id,
    kind: "post",
    src: "/demo/outfit-w01.jpg",
    alt: `look ${id}`,
    ...extra,
  }) as ProfileTileData;

function renderGrid(props: Partial<ProfileGridProps>) {
  return render(
    <ProfileGrid
      tab="looks"
      state={{ status: "ready", tiles: [] }}
      own={false}
      onOpen={() => {}}
      onRetry={() => {}}
      {...props}
    />,
  );
}

describe("ProfileGrid states", () => {
  it("ready draws one tile per look and opens the tapped one", async () => {
    const onOpen = vi.fn();
    renderGrid({
      state: { status: "ready", tiles: [tile("a"), tile("b")] },
      onOpen,
    });
    expect(
      screen.getByTestId("profile-grid").querySelectorAll("li"),
    ).toHaveLength(2);
    await userEvent.click(screen.getByRole("button", { name: /look b/ }));
    expect(onOpen).toHaveBeenCalledWith(expect.objectContaining({ id: "b" }));
  });

  it("a Reel tile shows its view count and a repost its glyph", () => {
    renderGrid({
      tab: "reposts",
      state: {
        status: "ready",
        tiles: [tile("r1", { kind: "reel", views: 12400, reposted: true })],
      },
    });
    expect(screen.getByTestId("views-chip")).toHaveTextContent("12.4k");
    expect(screen.getByTestId("repost-badge")).toBeInTheDocument();
  });

  it("your own empty Reposts and Tagged tabs speak to you", () => {
    const { rerender } = renderGrid({ tab: "reposts", own: true });
    expect(
      screen.getByText("Looks and Reels you repost show up here."),
    ).toBeInTheDocument();
    rerender(
      <ProfileGrid
        tab="tagged"
        state={{ status: "ready", tiles: [] }}
        own
        onOpen={() => {}}
        onRetry={() => {}}
      />,
    );
    expect(
      screen.getByText("Looks designers tag you in show up here."),
    ).toBeInTheDocument();
  });

  it("a shopper's own Looks tab is the saved looks", () => {
    renderGrid({ own: true, looksAreSaved: true });
    expect(screen.getByText("No saved looks yet")).toBeInTheDocument();
  });

  it("a private account lists nothing", () => {
    renderGrid({ state: { status: "private" } });
    expect(screen.getByText("This account is private")).toBeInTheDocument();
    expectGlyph(document.body, Lock);
    expect(
      screen.getByText("Follow this designer to see their looks."),
    ).toBeInTheDocument();
    expect(screen.queryByTestId("profile-grid")).toBeNull();
  });
});

describe("ProfileGrid paging", () => {
  afterEach(() => vi.unstubAllGlobals());

  const more = (extra = {}) => ({
    hasMore: true,
    loadingMore: false,
    loadMoreFailed: false,
    loadMore: vi.fn(),
    ...extra,
  });

  it("asks for the next page as the end of the grid scrolls in", async () => {
    const watch = stubIntersection();
    const next = more();
    renderGrid({
      state: { status: "ready", tiles: [tile("a"), tile("b")] },
      more: next,
    });
    await watch.enter();
    expect(next.loadMore).toHaveBeenCalledTimes(1);
  });

  it("a failed page shows Try Again under the grid, and the last page shows nothing", async () => {
    stubIntersection();
    const next = more({ loadMoreFailed: true });
    const { unmount } = renderGrid({
      state: { status: "ready", tiles: [tile("a")] },
      more: next,
    });
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(next.loadMore).toHaveBeenCalledTimes(1);
    unmount();
    renderGrid({
      state: { status: "ready", tiles: [tile("a")] },
      more: more({ hasMore: false }),
    });
    expect(screen.queryByTestId("profile-footer")).toBeNull();
  });
});
