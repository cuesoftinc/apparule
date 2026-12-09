import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";

vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => "NGN",
}));
vi.mock("@/controllers/use-fx-rates", () => ({ useFxRates: () => null }));

import { PostCard } from "./PostCard";
import { fixturePost } from "./fixtures";

const href = "/dashboard/try-on/post-1";

describe("PostCard Try On action (R16)", () => {
  it("shows only when the post is try_on_ready", () => {
    const { rerender } = render(
      <PostCard
        post={{ ...fixturePost, try_on_ready: true }}
        tryOnHref={href}
      />,
    );
    expect(screen.getByTestId("try-on-action")).toHaveAttribute("href", href);
    rerender(
      <PostCard
        post={{ ...fixturePost, try_on_ready: false }}
        tryOnHref={href}
      />,
    );
    expect(screen.queryByTestId("try-on-action")).not.toBeInTheDocument();
    rerender(<PostCard post={fixturePost} tryOnHref={href} />);
    expect(screen.queryByTestId("try-on-action")).not.toBeInTheDocument();
  });

  it("needs a place to go, and sits beside Request This Outfit", () => {
    const post = { ...fixturePost, try_on_ready: true };
    const { rerender } = render(<PostCard post={post} />);
    expect(screen.queryByTestId("try-on-action")).not.toBeInTheDocument();
    rerender(<PostCard post={post} tryOnHref={href} onRequest={() => {}} />);
    expect(screen.getByTestId("try-on-action")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Request This Outfit" }),
    ).toBeInTheDocument();
  });
});
