import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { TabBar } from "@/components/ui/TabBar";
import { PhoneHomeHeader, phoneTabItems } from "./PhoneChrome";

const items = (reels = true) =>
  phoneTabItems({
    reels,
    profileHref: "/dashboard/kiki.adeyemi",
    avatarUrl: null,
    name: "Kiki Adeyemi",
  });

describe("phone tabs on the floating glass bar (C61)", () => {
  const bar = (activeKey = "home", reels = true) =>
    render(<TabBar dock activeKey={activeKey} items={items(reels)} />);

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
    bar("home", false);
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

  it("the active Home tab draws the filled house", () => {
    bar("home");
    expect(
      screen
        .getByRole("link", { name: "Home" })
        .querySelector("svg path[fill-rule]"),
    ).not.toBeNull();
    const discover = screen.getByRole("link", { name: "Discover" });
    expect(discover.querySelector("svg path[fill-rule]")).toBeNull();
  });

  it("floats: fixed glass with no scrim or fade under it", () => {
    bar();
    expect(screen.getByTestId("floating-bar-dock")).toHaveAttribute(
      "data-placement",
      "fixed",
    );
    const nav = screen.getByRole("navigation", { name: "Tabs" });
    expect(nav).toHaveClass("ap-glass");
    expect(nav.querySelector(".bg-gradient-to-t")).toBeNull();
  });

  it("is centred and never stretched edge to edge", () => {
    bar();
    const nav = screen.getByRole("navigation", { name: "Tabs" });
    expect(nav.className).not.toContain("w-full");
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

  it("is a sticky top bar that slides away on scroll", () => {
    render(<PhoneHomeHeader onCreate={() => {}} unread={false} />);
    const header = screen.getByRole("banner");
    expect(header).toHaveAttribute("data-hide-on-scroll", "top");
    expect(header.className).toContain("sticky");
  });
});
