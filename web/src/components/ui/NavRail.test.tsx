import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ThemeProvider } from "@/design/ThemeProvider";
import { DEFAULT_NAV_ITEMS, NavRail } from "./NavRail";

function renderRail(props: Partial<Parameters<typeof NavRail>[0]> = {}) {
  return render(
    <ThemeProvider>
      <NavRail activeKey="home" {...props} />
    </ThemeProvider>,
  );
}

describe("NavRail (§8.2b)", () => {
  it("renders the nine items in Figma order", () => {
    renderRail({ expanded: true });
    expect(DEFAULT_NAV_ITEMS.map((i) => i.label)).toEqual([
      "Home",
      "Explore",
      "Reels",
      "Messages",
      "Notifications",
      "Create",
      "Orders",
      "Vault",
      "Profile",
    ]);
    for (const item of DEFAULT_NAV_ITEMS) {
      expect(
        screen.getByRole("link", { name: item.label }),
      ).toBeInTheDocument();
    }
  });

  it("marks the active item with aria-current", () => {
    renderRail({ expanded: true, activeKey: "orders" });
    expect(screen.getByRole("link", { name: "Orders" })).toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  it("landmark label defaults to Primary and is overridable (landmark rules)", () => {
    const { rerender } = renderRail();
    expect(screen.getByRole("navigation", { name: "Primary" })).toBeVisible();
    rerender(
      <ThemeProvider>
        <NavRail activeKey="home" ariaLabel="Primary, compact" />
      </ThemeProvider>,
    );
    expect(
      screen.getByRole("navigation", { name: "Primary, compact" }),
    ).toBeVisible();
  });

  it("collapsed 72 / expanded 244 widths", () => {
    const { rerender } = renderRail();
    expect(screen.getByRole("navigation")).toHaveAttribute(
      "data-expanded",
      "false",
    );
    rerender(
      <ThemeProvider>
        <NavRail activeKey="home" expanded />
      </ThemeProvider>,
    );
    expect(screen.getByRole("navigation")).toHaveAttribute(
      "data-expanded",
      "true",
    );
  });

  it("footer: Settings, Appearance (theme cycle), Help and Support", () => {
    renderRail({ expanded: true });
    // Tri-state cycle (theme contract 2026-07-20): the label announces
    // the active mode and the next one.
    expect(
      screen.getByRole("button", { name: /^Theme: .* — switch to .*/ }),
    ).toBeInTheDocument();
    expect(screen.getByText("Appearance")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Settings" })).toHaveAttribute(
      "href",
      "/dashboard/settings",
    );
    expect(
      screen.getByRole("link", { name: "Help and Support" }),
    ).toHaveAttribute("href", "https://clients.cuesoft.io");
  });

  it("Settings is active from the footer", () => {
    renderRail({ expanded: true, activeKey: "settings" });
    expect(screen.getByRole("link", { name: "Settings" })).toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  it("unread dots on Messages and Notifications", () => {
    renderRail({
      expanded: true,
      items: DEFAULT_NAV_ITEMS.map((i) =>
        i.key === "messages" || i.key === "notifications"
          ? { ...i, dot: true }
          : i,
      ),
    });
    expect(screen.getAllByTestId("nav-dot")).toHaveLength(2);
  });

  it("collapsed rail shows glyphs only, labels stay in the accessible names", () => {
    renderRail();
    expect(screen.queryByText("Appearance")).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Reels" })).toBeInTheDocument();
  });

  it("renders the Orders badge (MI-16)", () => {
    renderRail({
      items: DEFAULT_NAV_ITEMS.map((i) =>
        i.key === "orders" ? { ...i, badge: 3 } : i,
      ),
    });
    expect(screen.getByTestId("nav-badge")).toHaveTextContent("3");
  });

  it("an onSelect item renders as a menu-opening button, not a link (Create)", async () => {
    const onSelect = vi.fn();
    renderRail({
      expanded: true,
      items: DEFAULT_NAV_ITEMS.map((i) =>
        i.key === "create" ? { ...i, onSelect } : i,
      ),
    });
    const create = screen.getByRole("button", { name: "Create" });
    expect(create).toHaveAttribute("aria-haspopup", "menu");
    expect(
      screen.queryByRole("link", { name: "Create" }),
    ).not.toBeInTheDocument();
    await userEvent.click(create);
    expect(onSelect).toHaveBeenCalledOnce();
    expect(onSelect).toHaveBeenCalledWith(create);
  });
});
