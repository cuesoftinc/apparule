import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
const viewerCurrency = vi.hoisted(() => ({ code: "NGN" as string | null }));
vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => viewerCurrency.code,
}));
const fx = vi.hoisted(() => ({
  table: null as import("@/models/entities/fx").FxTable | null,
}));
vi.mock("@/controllers/use-fx-rates", () => ({ useFxRates: () => fx.table }));
import { PostCard } from "./PostCard";
import { fixturePost } from "./fixtures";
import { readFxTable } from "@/models/entities/fx";
import { MOCK_FX_RATES } from "@/mocks/fx-rates";

fx.table = readFxTable(MOCK_FX_RATES);

describe("PostCard (§3 anatomy + §8.2)", () => {
  it("renders the full anatomy: header, media, actions, count, caption, CTA, timestamp", () => {
    render(<PostCard post={fixturePost} onRequest={() => {}} />);
    expect(screen.getAllByText("Amara Designs").length).toBeGreaterThan(0);
    expect(screen.getByTestId("post-media")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /^Like(,|$)/ }),
    ).toBeInTheDocument();
    // the count shows once beside the heart, with a screen-reader line
    expect(screen.queryByTestId("liked-line")).toBeNull();
    expect(screen.getAllByText("214 likes")).toHaveLength(1);
    expect(
      screen.getByRole("button", { name: "Request This Outfit" }),
    ).toBeInTheDocument();
  });

  it("CTA axis: without onRequest there is no request button", () => {
    render(<PostCard post={fixturePost} />);
    expect(
      screen.queryByRole("button", { name: "Request This Outfit" }),
    ).not.toBeInTheDocument();
  });

  it("media axis: carousel dots for multi-image posts only", () => {
    const { rerender } = render(<PostCard post={fixturePost} />);
    expect(screen.getByTestId("carousel-dots")).toBeInTheDocument();
    rerender(
      <PostCard
        post={{ ...fixturePost, media: fixturePost.media.slice(0, 1) }}
      />,
    );
    expect(screen.queryByTestId("carousel-dots")).not.toBeInTheDocument();
  });

  it("carousel advances via the chevrons (MI-4)", async () => {
    render(<PostCard post={fixturePost} />);
    expect(
      screen.queryByRole("button", { name: "Previous image" }),
    ).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Next image" }));
    expect(
      screen.getByRole("button", { name: "Previous image" }),
    ).toBeInTheDocument();
  });

  it("skeleton state renders the placeholder card (MI-19)", () => {
    const { container } = render(<PostCard skeleton />);
    expect(container.querySelector('[data-kind="card"]')).not.toBeNull();
    expect(screen.queryByTestId("post-card")).not.toBeInTheDocument();
  });

  it("double-tap on media likes once + bursts the 96px heart (MI-1)", () => {
    const onToggleLike = vi.fn();
    render(<PostCard post={fixturePost} onToggleLike={onToggleLike} />);
    const media = screen.getByTestId("post-media");
    fireEvent.click(media);
    fireEvent.click(media);
    expect(onToggleLike).toHaveBeenCalledOnce();
    expect(screen.getByTestId("big-heart")).toBeInTheDocument();
  });

  it("double-tap never unlikes (MI-1 optimistic like only)", () => {
    const onToggleLike = vi.fn();
    render(
      <PostCard
        post={{ ...fixturePost, liked: true }}
        onToggleLike={onToggleLike}
      />,
    );
    const media = screen.getByTestId("post-media");
    fireEvent.click(media);
    fireEvent.click(media);
    expect(onToggleLike).not.toHaveBeenCalled();
  });

  it("authorHref links the header (avatar + username) and caption username (entity-nav rule)", () => {
    render(
      <PostCard post={fixturePost} authorHref="/dashboard/amara.designs" />,
    );
    const header = screen.getByTestId("post-author-link");
    expect(header).toHaveAttribute("href", "/dashboard/amara.designs");
    expect(header).toHaveTextContent("Amara Designs");
    // header link + caption link — both real anchors
    const links = screen
      .getAllByRole("link")
      .filter((a) => a.getAttribute("href") === "/dashboard/amara.designs");
    expect(links.length).toBe(2);
  });

  it("without authorHref the card stays inert (marketing mocks, gallery)", () => {
    render(<PostCard post={fixturePost} />);
    expect(screen.queryByRole("link")).not.toBeInTheDocument();
    expect(screen.queryByTestId("post-author-link")).not.toBeInTheDocument();
  });
});

describe("PostCard (Figma Feed Post)", () => {
  it("header carries the display name and 'city · Made to Measure'", () => {
    render(
      <PostCard
        post={{
          ...fixturePost,
          designer: { ...fixturePost.designer, city: "Abuja" },
        }}
      />,
    );
    expect(screen.getByText("Abuja · Made to Measure")).toBeInTheDocument();
    expect(screen.getAllByText("Amara Designs").length).toBeGreaterThan(0);
  });

  it("action row shows compact counts and Repost, Share", () => {
    render(
      <PostCard
        post={{
          ...fixturePost,
          like_count: 4700,
          comment_count: 86,
          repost_count: 64,
          share_count: 312,
        }}
      />,
    );
    for (const text of ["4.7k", "86", "64", "312"]) {
      expect(screen.getAllByText(text).length).toBeGreaterThan(0);
    }
    expect(
      screen.getByRole("button", { name: /^Repost(,|$)/ }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /^Share(,|$)/ }),
    ).toBeInTheDocument();
  });

  it("repost toggles through the handler", async () => {
    const onToggleRepost = vi.fn();
    render(<PostCard post={fixturePost} onToggleRepost={onToggleRepost} />);
    await userEvent.click(screen.getByRole("button", { name: /^Repost(,|$)/ }));
    expect(onToggleRepost).toHaveBeenCalledOnce();
  });

  it("price row: a foreign price shows the naira hint and Fits You", () => {
    render(
      <PostCard
        post={{
          ...fixturePost,
          currency: "GBP",
          base_price_cents: 72000,
          fits_you: true,
        }}
      />,
    );
    expect(screen.getByText("£720")).toBeInTheDocument();
    expect(screen.getByText("about ₦1.2m")).toBeInTheDocument();
    expect(screen.getByTestId("fits-badge")).toHaveTextContent("Fits You");
  });

  it("the hint is in the viewer's own currency, and absent when unknown", () => {
    const post = { ...fixturePost, currency: "GBP", base_price_cents: 72000 };
    viewerCurrency.code = "USD";
    const { unmount } = render(<PostCard post={post} />);
    expect(screen.getByText("about $792")).toBeInTheDocument();
    expect(screen.queryByText(/about ₦/)).not.toBeInTheDocument();
    unmount();
    viewerCurrency.code = null;
    render(<PostCard post={post} />);
    expect(screen.queryByText(/^about /)).not.toBeInTheDocument();
    viewerCurrency.code = "NGN";
  });

  it("the hint reads the API's own rates, and is absent until they are known", () => {
    const post = { ...fixturePost, currency: "GBP", base_price_cents: 72000 };
    viewerCurrency.code = "USD";
    fx.table = { base: "NGN", perUnit: { NGN: 1, USD: 1500, GBP: 2000 } };
    const { unmount } = render(<PostCard post={post} />);
    expect(screen.getByText("about $960")).toBeInTheDocument();
    unmount();
    fx.table = null;
    render(<PostCard post={post} />);
    expect(screen.getByText("£720")).toBeInTheDocument();
    expect(screen.queryByText(/^about /)).not.toBeInTheDocument();
    fx.table = readFxTable(MOCK_FX_RATES);
    viewerCurrency.code = "NGN";
  });

  it("naira prices carry no hint and no badge without fits_you", () => {
    render(<PostCard post={fixturePost} />);
    expect(screen.queryByText(/^about /)).not.toBeInTheDocument();
    expect(screen.queryByTestId("fits-badge")).not.toBeInTheDocument();
  });

  it("sponsored: chip on the media, 'Sponsored' in the header, no repost control", () => {
    render(
      <PostCard
        post={{
          ...fixturePost,
          sponsored: {
            serve_id: "serve-1",
            label: "Sponsored",
            advertiser: {
              id: "acct-amara",
              username: "amaradesigns",
              display_name: "Amara Designs",
              avatar_url: null,
            },
            cta: "Request this outfit",
            expires_at: "2026-12-07T00:00:00Z",
          },
        }}
      />,
    );
    expect(screen.getByTestId("sponsored-chip")).toBeInTheDocument();
    expect(
      screen.getByText(/^Sponsored · Made to Measure/),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: /^Repost(,|$)/ }),
    ).not.toBeInTheDocument();
  });

  it("Following reposts name who reposted", () => {
    render(
      <PostCard
        post={{
          ...fixturePost,
          reposted_by: {
            account: { username: "tunde.o", display_name: "Tunde Okonkwo" },
            others: 2,
          },
        }}
      />,
    );
    expect(screen.getByTestId("reposted-by")).toHaveTextContent(
      "Reposted by Tunde Okonkwo and 2 others",
    );
  });

  it("story ring shows around the header avatar when the designer has an unseen story", () => {
    const { container, rerender } = render(
      <PostCard post={fixturePost} storyRing />,
    );
    expect(container.querySelector('[data-ring="gradient"]')).not.toBeNull();
    rerender(<PostCard post={fixturePost} />);
    expect(container.querySelector('[data-ring="gradient"]')).toBeNull();
  });
});
