import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import {
  MessagingRestrictedBanner,
  RestrictedComposer,
  isMessagingRestricted,
} from "./MessagingRestricted";

describe("isMessagingRestricted", () => {
  const now = new Date("2026-12-06T12:00:00Z");

  it("is true until the date passes", () => {
    expect(isMessagingRestricted("2026-12-12T09:00:00Z", now)).toBe(true);
    expect(isMessagingRestricted("2026-12-05T09:00:00Z", now)).toBe(false);
  });

  it("is false when nothing is set", () => {
    expect(isMessagingRestricted(null, now)).toBe(false);
    expect(isMessagingRestricted(undefined, now)).toBe(false);
  });
});

describe("MessagingRestrictedBanner", () => {
  it("names the date, says chats stay readable and warns without an alert role", () => {
    render(<MessagingRestrictedBanner until="2026-12-12T09:00:00Z" />);
    expect(screen.getByRole("status")).toHaveTextContent(
      "Messaging is restricted",
    );
    expect(
      screen.getByText(
        "You cannot send messages until 12 Dec after reports from other members. You can still read your chats.",
      ),
    ).toBeInTheDocument();
  });

  it("has no Ask for Review button where no appeal can be sent", () => {
    render(<MessagingRestrictedBanner until="2026-12-12T09:00:00Z" />);
    expect(screen.queryByRole("button", { name: "Ask for Review" })).toBeNull();
  });

  it("Ask for Review calls the appeal handler", () => {
    const onAsk = vi.fn();
    render(
      <MessagingRestrictedBanner
        until="2026-12-12T09:00:00Z"
        onAskForReview={onAsk}
      />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Ask for Review" }));
    expect(onAsk).toHaveBeenCalledTimes(1);
  });
});

describe("RestrictedComposer", () => {
  it("is disabled and says why", () => {
    render(<RestrictedComposer />);
    expect(screen.getByTestId("restricted-composer")).toHaveAttribute(
      "aria-disabled",
      "true",
    );
    expect(screen.getByText("Messaging is restricted")).toBeInTheDocument();
  });
});
