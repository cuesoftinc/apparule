import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { PhoneHomeHeader, PhoneTabBar } from "./PhoneChrome";

describe("PhoneTabBar (floating glass bar, C61)", () => {
  const bar = (activeKey = "home", messagesDot = false) =>
    render(
      <PhoneTabBar
        activeKey={activeKey}
        messagesDot={messagesDot}
        profileHref="/dashboard/kiki.adeyemi"
        avatarUrl={null}
        name="Kiki Adeyemi"
      />,
    );

  it("is Home · Reels · Messages · Discover · You, active marked", () => {
    bar("explore");
    const links = screen.getAllByRole("link");
    expect(links.map((l) => l.getAttribute("aria-label"))).toEqual([
      "Home",
      "Reels",
      "Messages",
      "Discover",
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
        messagesDot={false}
        hiddenKeys={["reels"]}
        profileHref="/dashboard/kiki.adeyemi"
        avatarUrl={null}
        name="Kiki Adeyemi"
      />,
    );
    expect(
      screen.getAllByRole("link").map((l) => l.getAttribute("aria-label")),
    ).toEqual(["Home", "Messages", "Discover", "You"]);
  });

  it("the unread dot sits on Messages", () => {
    bar("home", true);
    expect(screen.getByTestId("nav-dot")).toBeInTheDocument();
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
    expect(nav.className).toContain("left-1/2");
    expect(nav.className).not.toContain("inset-x");
  });
});

describe("PhoneHomeHeader (D-0)", () => {
  it("plus opens Create, bell links to Notifications with the unread dot", async () => {
    const onCreate = vi.fn();
    render(<PhoneHomeHeader onCreate={onCreate} unread />);
    await userEvent.click(screen.getByRole("button", { name: "Create" }));
    expect(onCreate).toHaveBeenCalled();
    expect(screen.getByRole("link", { name: "Notifications" })).toHaveAttribute(
      "href",
      "/dashboard/notifications",
    );
    expect(screen.getByTestId("bell-dot")).toBeInTheDocument();
  });
});
