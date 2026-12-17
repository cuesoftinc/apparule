import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { NotificationRow } from "./NotificationRow";
import { fixtureNotification } from "./fixtures";

describe("NotificationRow (§8.2b)", () => {
  it("unread rows carry the dot + emphasis", () => {
    render(<NotificationRow notification={fixtureNotification} />);
    expect(screen.getByTestId("unread-dot")).toBeInTheDocument();
  });

  it("names the sender by display name, never the raw handle", () => {
    render(
      <NotificationRow
        notification={{
          ...fixtureNotification,
          text: "Test started work on your order #APR-1598",
          actor: {
            username: "member_dcd33b",
            display_name: "Test",
            avatar_url: null,
          },
        }}
      />,
    );
    expect(screen.queryByText(/member_dcd33b/)).not.toBeInTheDocument();
    expect(screen.getByText("Test")).toBeInTheDocument();
    expect(
      screen.getByText(/started work on your order #APR-1598/),
    ).toBeInTheDocument();
  });

  it("read rows drop the dot", () => {
    render(
      <NotificationRow
        notification={{
          ...fixtureNotification,
          read_at: new Date().toISOString(),
        }}
      />,
    );
    expect(screen.queryByTestId("unread-dot")).not.toBeInTheDocument();
  });

  it("trailing: post thumb for content rows, Follow Back for follow rows", async () => {
    const onFollowBack = vi.fn();
    const { rerender } = render(
      <NotificationRow notification={fixtureNotification} />,
    );
    expect(document.querySelector("img")).not.toBeNull();
    rerender(
      <NotificationRow
        notification={{
          ...fixtureNotification,
          kind: "follow",
          thumb_url: null,
        }}
        onFollowBack={onFollowBack}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Follow Back" }));
    expect(onFollowBack).toHaveBeenCalledOnce();
  });

  it("the thumb is inside the opener, so clicking it opens the row", async () => {
    const onOpen = vi.fn();
    render(
      <NotificationRow notification={fixtureNotification} onOpen={onOpen} />,
    );
    const img = document.querySelector("img")!;
    expect(img.closest("button")).not.toBeNull();
    await userEvent.click(img);
    expect(onOpen).toHaveBeenCalledOnce();
  });

  it("Follow Back is the outlined button of the Notifications masters", () => {
    render(
      <NotificationRow
        notification={{ ...fixtureNotification, kind: "follow" }}
        onFollowBack={() => {}}
      />,
    );
    expect(screen.getByRole("button", { name: "Follow Back" })).toHaveAttribute(
      "data-kind",
      "secondary",
    );
  });

  it("a row with onDismiss carries a Clear control that dismisses without opening", async () => {
    const onDismiss = vi.fn();
    const onOpen = vi.fn();
    const { rerender } = render(
      <NotificationRow
        notification={fixtureNotification}
        onOpen={onOpen}
        onDismiss={onDismiss}
      />,
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Clear notification" }),
    );
    expect(onDismiss).toHaveBeenCalledOnce();
    expect(onOpen).not.toHaveBeenCalled();
    rerender(
      <NotificationRow notification={fixtureNotification} onOpen={onOpen} />,
    );
    expect(
      screen.queryByRole("button", { name: "Clear notification" }),
    ).toBeNull();
  });
});
