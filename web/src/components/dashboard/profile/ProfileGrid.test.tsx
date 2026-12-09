import { expectGlyph } from "@/components/ui/test-glyph";
import { Lock } from "lucide-react";
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ProfileTileData } from "@/models";
import { layoutOf } from "@/components/ui/test-layout";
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
  it("loading draws two rows of skeleton tiles at every column count and marks the panel busy", () => {
    renderGrid({ state: { status: "loading" } });
    const tiles = [
      ...screen.getByTestId("profile-grid-skeleton").querySelectorAll("li"),
    ];
    // 3 columns: tiles 0-5; 4 from 1024: 0-7; 5 from 1280: 0-9
    expect(tiles).toHaveLength(10);
    expect(tiles.filter((li) => !li.className.includes("hidden"))).toHaveLength(
      6,
    );
    expect(
      tiles.filter((li) => li.className === "hidden lg:block"),
    ).toHaveLength(2);
    expect(
      tiles.filter((li) => li.className === "hidden xl:block"),
    ).toHaveLength(2);
    expect(screen.getByRole("tabpanel")).toHaveAttribute("aria-busy", "true");
  });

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

  it.each([
    ["looks", "No looks yet", "Looks will appear here."],
    ["reels", "No Reels yet", "Reels this designer posts show up here."],
    ["reposts", "No reposts yet", "Looks and Reels they repost show up here."],
    ["tagged", "No tagged looks yet", "Looks that tag them show up here."],
  ] as const)("empty %s tab reads %s", (tab, title, line) => {
    renderGrid({ tab });
    expect(screen.getByText(title)).toBeInTheDocument();
    expect(screen.getByText(line)).toBeInTheDocument();
    expect(screen.queryByRole("button")).toBeNull();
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

  it("an error names the tab and Try Again retries", async () => {
    const onRetry = vi.fn();
    renderGrid({ tab: "reels", state: { status: "error" }, onRetry });
    expect(screen.getByText("Couldn’t load Reels")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onRetry).toHaveBeenCalledTimes(1);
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

describe("ProfileGrid skeleton matches the loaded grid (R35)", () => {
  it("loading and loaded share the columns and the tile shape", () => {
    const tiles = (list: Element) => [...list.querySelectorAll("li")];
    const loading = renderGrid({ state: { status: "loading" } });
    const skeleton = layoutOf(
      screen.getByTestId("profile-grid-skeleton"),
      tiles,
    );
    loading.unmount();
    renderGrid({
      state: {
        status: "ready",
        tiles: Array.from({ length: 12 }, (_, i) => tile(`t${i}`)),
      },
    });
    const loaded = layoutOf(screen.getByTestId("profile-grid"), tiles);
    expect(skeleton.columns.length).toBeGreaterThan(0);
    expect(skeleton.aspect).toBe("aspect-[129.667/172]");
    expect(skeleton.columns).toEqual(loaded.columns);
    expect(skeleton.aspect).toBe(loaded.aspect);
    expect(skeleton.count).toBeGreaterThanOrEqual(6);
  });
});
