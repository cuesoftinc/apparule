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

  it("is Home · Discover · Measure · Reels · You, active marked", () => {
    bar("explore");
    const links = screen.getAllByRole("link");
    expect(links.map((l) => l.getAttribute("aria-label"))).toEqual([
      "Home",
      "Discover",
      "Measure",
      "Reels",
      "You",
    ]);
    expect(screen.getByRole("link", { name: "Discover" })).toHaveAttribute(
      "aria-current",
      "page",
    );
    expect(screen.getByRole("link", { name: "You" })).toHaveAttribute(
      "href",
      "/dashboard/kiki.adeyemi",
    );
  });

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

  it("Measure sits in the centre", () => {
    bar();
    const labels = screen
      .getAllByRole("link")
      .map((l) => l.getAttribute("aria-label"));
    expect(labels[2]).toBe("Measure");
  });

  it("floats: fixed, glass, with no scrim or fade under it", () => {
    bar();
    const nav = screen.getByRole("navigation", { name: "Tabs" });
    expect(nav.className).toContain("fixed");
    expect(nav.className).toContain("backdrop-blur");
    expect(nav.querySelector(".bg-gradient-to-t")).toBeNull();
  });

  it("is the app's centred 358 px pill, never stretched edge to edge", () => {
    bar();
    const nav = screen.getByRole("navigation", { name: "Tabs" });
    expect(nav.className).toContain("w-[358px]");
    expect(nav.className).toContain("start-1/2");
    expect(nav.className).not.toContain("inset-x");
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
