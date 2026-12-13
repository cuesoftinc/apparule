import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ProfileHeader, ProfileHeaderSkeleton } from "./ProfileHeader";

const stats = (onFollowers = () => {}, onFollowing = () => {}) => [
  { label: "Looks", figure: 126 },
  { label: "Followers", figure: 18600, onClick: onFollowers },
  { label: "Following", figure: 412, onClick: onFollowing },
];

describe("ProfileHeader (Figma Profile Header)", () => {
  it("shows the name, bio, designer line and compact counts", () => {
    render(
      <ProfileHeader
        name="Atelier Zainab"
        avatarSrc={null}
        ring="unseen"
        stats={stats()}
        bio="Aso oke and ankara, made to measure in Abuja."
        meta="Abuja · Made to Measure · Ready in 10 days"
      />,
    );
    expect(screen.getByText("Atelier Zainab")).toBeInTheDocument();
    expect(screen.getByText(/made to measure in Abuja/)).toBeInTheDocument();
    expect(
      screen.getByText("Abuja · Made to Measure · Ready in 10 days"),
    ).toBeInTheDocument();
    expect(screen.getByTestId("stat-looks")).toHaveTextContent("126 Looks");
    expect(screen.getByTestId("stat-followers")).toHaveTextContent(
      "18.6k Followers",
    );
  });

  it("links a web address in the bio and reads one Look in the singular", () => {
    render(
      <ProfileHeader
        name="Atelier"
        avatarSrc={null}
        ring="seen"
        stats={[{ id: "looks", label: "Look", figure: 1 }]}
        bio="Lagos · https://instagram.com/refatelier"
      />,
    );
    expect(
      screen.getByRole("link", { name: "instagram.com/refatelier" }),
    ).toHaveAttribute("href", "https://instagram.com/refatelier");
    expect(screen.getByTestId("stat-looks")).toHaveTextContent("1 Look");
  });

  it("Followers and Following are buttons; Looks is plain text", async () => {
    const onFollowers = vi.fn();
    const onFollowing = vi.fn();
    render(
      <ProfileHeader
        name="Ibukun"
        avatarSrc={null}
        ring="own-add"
        stats={stats(onFollowers, onFollowing)}
      />,
    );
    expect(screen.getByTestId("stat-looks").tagName).toBe("DIV");
    await userEvent.click(
      screen.getByRole("button", { name: "18.6k Followers" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "412 Following" }),
    );
    expect(onFollowers).toHaveBeenCalledTimes(1);
    expect(onFollowing).toHaveBeenCalledTimes(1);
  });

  it("the ring follows the kind: Own Add, Unseen or Seen", () => {
    const { container, rerender } = render(
      <ProfileHeader
        name="Ibukun"
        avatarSrc={null}
        ring="own-add"
        stats={stats()}
      />,
    );
    expect(container.querySelector('[data-kind="own-add"]')).not.toBeNull();
    rerender(
      <ProfileHeader
        name="Zainab"
        avatarSrc={null}
        ring="unseen"
        stats={stats()}
      />,
    );
    expect(container.querySelector('[data-kind="unseen"]')).not.toBeNull();
  });

  it("the own avatar is a button that opens the story creator", async () => {
    const onAvatar = vi.fn();
    render(
      <ProfileHeader
        name="Ibukun"
        avatarSrc={null}
        ring="own-add"
        onAvatar={onAvatar}
        stats={stats()}
      />,
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Add to your story" }),
    );
    expect(onAvatar).toHaveBeenCalled();
  });

  it("draws the primary and secondary buttons; Follow is accent, others soft", async () => {
    const onFollow = vi.fn();
    render(
      <ProfileHeader
        name="Zainab"
        avatarSrc={null}
        ring="unseen"
        stats={stats()}
        primary={{ label: "Follow", tone: "accent", onClick: onFollow }}
        secondary={{ label: "Message", onClick: () => {} }}
      />,
    );
    const follow = screen.getByRole("button", { name: "Follow" });
    expect(follow).toHaveAttribute("data-tone", "accent");
    expect(screen.getByRole("button", { name: "Message" })).toHaveAttribute(
      "data-tone",
      "soft",
    );
    await userEvent.click(follow);
    expect(onFollow).toHaveBeenCalledTimes(1);
  });

  it("a disabled primary (the grid is loading) does not fire", async () => {
    const onFollow = vi.fn();
    render(
      <ProfileHeader
        name="Zainab"
        avatarSrc={null}
        ring="unseen"
        stats={stats()}
        primary={{ label: "Follow", disabled: true, onClick: onFollow }}
        secondary={{ label: "Message", onClick: () => {} }}
      />,
    );
    const follow = screen.getByRole("button", { name: "Follow" });
    expect(follow).toBeDisabled();
    await userEvent.click(follow);
    expect(onFollow).not.toHaveBeenCalled();
  });

  it("without a primary the secondary stands alone", () => {
    render(
      <ProfileHeader
        name="Ada"
        avatarSrc={null}
        ring="seen"
        stats={stats()}
        secondary={{ label: "Message", onClick: () => {} }}
      />,
    );
    expect(screen.getAllByRole("button", { name: /Message/ })).toHaveLength(1);
    expect(screen.queryByRole("button", { name: "Follow" })).toBeNull();
  });

  it("the skeleton is hidden from assistive tech", () => {
    render(<ProfileHeaderSkeleton />);
    expect(screen.getByTestId("profile-header-skeleton")).toHaveAttribute(
      "aria-hidden",
      "true",
    );
  });
});
