import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CommentRow } from "./CommentRow";
import { fixtureComment } from "./fixtures";

const row = (props: Partial<React.ComponentProps<typeof CommentRow>> = {}) =>
  render(
    <ul>
      <CommentRow comment={fixtureComment} {...props} />
    </ul>,
  );

describe("CommentRow", () => {
  it("renders username, body, like count and the like control", () => {
    row();
    expect(screen.getByText("kiki.adeyemi")).toBeInTheDocument();
    expect(screen.getByText(/Obsessed with the shoulders/)).toBeInTheDocument();
    expect(screen.getByText("12")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Like comment" }),
    ).toBeInTheDocument();
  });

  it("the panel density counts under the heart", () => {
    row({ density: "panel" });
    expect(screen.getByText("12")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Like comment" }),
    ).toBeInTheDocument();
  });

  it("liked state flips the label and the row mark", () => {
    const { container } = row({ comment: { ...fixtureComment, liked: true } });
    expect(container.querySelector("[data-liked]")).not.toBeNull();
    expect(
      screen.getByRole("button", { name: "Unlike comment" }),
    ).toBeInTheDocument();
  });

  it("posting dims the row and locks like in the list density", () => {
    const { container } = row({ posting: true });
    expect(container.querySelector("[data-posting]")).not.toBeNull();
    expect(screen.getByRole("button", { name: "Like comment" })).toBeDisabled();
    expect(screen.getByText("Posting…")).toBeInTheDocument();
  });

  it("a reply indents; Reply fires", async () => {
    const onReply = vi.fn();
    const { container } = row({ reply: true, onReply });
    expect(container.querySelector("li")!.className).toContain("ps-14");
    await userEvent.click(
      screen.getByRole("button", { name: /^Reply to kiki.adeyemi/ }),
    );
    expect(onReply).toHaveBeenCalledOnce();
  });

  it("the Author tag shows for the post's designer", () => {
    row({ isAuthor: true });
    expect(screen.getByText("Author")).toBeInTheDocument();
  });

  it("Report and Delete show only when offered and not posting", () => {
    row({ onReport: () => {}, onDelete: () => {} });
    expect(
      screen.getByRole("button", { name: /^Report .* comment/ }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /^Delete .* comment/ }),
    ).toBeInTheDocument();
  });

  it("authorHref links avatar and username to the profile", () => {
    row({ authorHref: "/dashboard/kiki.adeyemi" });
    expect(screen.getByTestId("comment-author-avatar")).toHaveAttribute(
      "href",
      "/dashboard/kiki.adeyemi",
    );
    expect(screen.getByRole("link", { name: "kiki.adeyemi" })).toHaveAttribute(
      "href",
      "/dashboard/kiki.adeyemi",
    );
  });

  it("without authorHref the row stays inert", () => {
    row();
    expect(screen.queryByRole("link")).not.toBeInTheDocument();
  });
});
