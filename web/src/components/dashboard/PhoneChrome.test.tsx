import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { PhoneHomeHeader, PhoneTabBar } from "./PhoneChrome";

describe("PhoneTabBar (floating glass bar, C61)", () => {
  const bar = (activeKey = "home") =>
    render(
      <PhoneTabBar
        activeKey={activeKey}
        profileHref="/dashboard/kiki.adeyemi"
        avatarUrl={null}
        name="Kiki Adeyemi"
      />,
    );

  it("leaves out a tab the deployment does not offer", () => {
    render(
      <PhoneTabBar
        activeKey="home"
        hiddenKeys={["reels"]}
        profileHref="/dashboard/kiki.adeyemi"
        avatarUrl={null}
        name="Kiki Adeyemi"
      />,
    );
    expect(
      screen.getAllByRole("link").map((l) => l.getAttribute("aria-label")),
    ).toEqual(["Home", "Discover", "Measure", "You"]);
  });

});

describe("PhoneHomeHeader (R16)", () => {
  it("plus left, heart and messages right, each with its unread dot", async () => {
    const onCreate = vi.fn();
    render(<PhoneHomeHeader onCreate={onCreate} unread messagesUnread />);
    expect(screen.getByRole("link", { name: "Messages" })).toHaveAttribute(
      "href",
      "/dashboard/messages",
    );
    expect(screen.getByTestId("nav-dot")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Create" }));
    expect(onCreate).toHaveBeenCalled();
    expect(screen.getByRole("link", { name: "Notifications" })).toHaveAttribute(
      "href",
      "/dashboard/notifications",
    );
    expect(screen.getByTestId("bell-dot")).toBeInTheDocument();
  });
});
