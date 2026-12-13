import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Avatar } from "./Avatar";
import { CommentRow } from "./CommentRow";
import { fixtureComment } from "./fixtures";
import { ProfileHeader } from "./ProfileHeader";
import { RoleBadges } from "./VerifiedBadge";

describe("RoleBadges (R122)", () => {
  it("draws Verified Press as a link to the outlet's press profile", () => {
    render(<RoleBadges person={{ username: "ada.o", press_verified: true }} />);
    const link = screen.getByRole("link", { name: "Verified Press" });
    expect(link).toHaveAttribute("href", "/press/ada.o");
    expect(screen.getByTestId("press-badge")).toHaveAttribute(
      "title",
      "Verified Press",
    );
    expect(screen.queryByTestId("buyer-badge")).toBeNull();
  });

  it("draws Verified Buyer with no link", () => {
    render(<RoleBadges person={{ username: "bo", buyer_verified: true }} />);
    expect(screen.getByTestId("buyer-badge")).toHaveAttribute(
      "title",
      "Verified Buyer",
    );
    expect(screen.queryByRole("link")).toBeNull();
  });

  it("draws both for an account that holds both, and nothing for neither", () => {
    const { unmount } = render(
      <RoleBadges
        person={{ username: "cy", press_verified: true, buyer_verified: true }}
      />,
    );
    expect(screen.getByTestId("press-badge")).toBeInTheDocument();
    expect(screen.getByTestId("buyer-badge")).toBeInTheDocument();
    unmount();
    const { container } = render(
      <RoleBadges
        person={{
          username: "di",
          press_verified: false,
          buyer_verified: false,
        }}
      />,
    );
    expect(container).toBeEmptyDOMElement();
  });

  it("leaves the designer badge on the avatar as it was", () => {
    render(<Avatar name="Amara Designs" verified />);
    expect(screen.getByTestId("verified-badge")).toHaveAttribute(
      "title",
      "Verified designer",
    );
  });
});

describe("badges by names", () => {
  it("shows the press badge by a comment author", () => {
    render(
      <CommentRow
        comment={{
          ...fixtureComment,
          author: { ...fixtureComment.author, press_verified: true },
        }}
      />,
    );
    expect(
      screen.getByRole("link", { name: "Verified Press" }),
    ).toHaveAttribute("href", `/press/${fixtureComment.author.username}`);
  });

  it("shows no badge by an ordinary comment author", () => {
    render(<CommentRow comment={fixtureComment} />);
    expect(screen.queryByTestId("role-badges")).toBeNull();
  });

  it("shows the badge beside the profile name", () => {
    render(
      <ProfileHeader
        name="Ada Obi"
        badges={
          <RoleBadges person={{ username: "ada.o", buyer_verified: true }} />
        }
        avatarSrc={null}
        ring="unseen"
        stats={[]}
      />,
    );
    expect(screen.getByText("Ada Obi")).toBeInTheDocument();
    expect(screen.getByTestId("buyer-badge")).toBeInTheDocument();
  });
});
