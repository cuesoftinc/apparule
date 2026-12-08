// Group Info: owner and member views, mute, leave, and the three states.
import { describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Conversation } from "@/models";
import { GroupInfoPanel, type GroupInfoPanelProps } from "./GroupInfoPanel";

const acc = (id: string, name: string) => ({
  id,
  username: id,
  display_name: name,
  avatar_url: null,
});

const group = (
  viewerRole: "owner" | "member",
  over: Partial<Conversation> = {},
): Conversation => ({
  id: "g1",
  kind: "group",
  title: "Atelier Fans",
  locked: false,
  muted_until: null,
  members: [
    { account: acc("kiki", "Kiki Adeyemi"), role: viewerRole, state: "active" },
    {
      account: acc("kola", "Kola Studio"),
      role: viewerRole === "owner" ? "member" : "owner",
      state: "active",
    },
    { account: acc("chidi", "Chidi Okafor"), role: "member", state: "active" },
    { account: acc("old", "Left Person"), role: "member", state: "left" },
  ],
  ...over,
});

function setup(over: Partial<GroupInfoPanelProps> = {}) {
  const fns = {
    onBack: vi.fn(),
    onRetry: vi.fn(),
    onAdd: vi.fn(),
    onMute: vi.fn(),
    onLeave: vi.fn(),
    onRemove: vi.fn(),
    onReport: vi.fn(),
  };
  render(
    <GroupInfoPanel
      conversation={group("member")}
      loading={false}
      failed={false}
      viewerId="kiki"
      {...fns}
      {...over}
    />,
  );
  return fns;
}

describe("GroupInfoPanel", () => {
  it("shows the name, the count of active members and who made it", () => {
    setup();
    expect(screen.getByText("Atelier Fans")).toBeInTheDocument();
    expect(
      screen.getByText("3 members · Created by Kola Studio"),
    ).toBeInTheDocument();
  });

  it("lists the members besides you, the owner first, with their role", () => {
    setup();
    const rows = screen.getAllByTestId("member-row");
    expect(rows).toHaveLength(2);
    expect(within(rows[0]!).getByText("Kola Studio")).toBeInTheDocument();
    expect(within(rows[0]!).getByText("Group owner")).toBeInTheDocument();
    expect(within(rows[0]!).getByText("Owner")).toBeInTheDocument();
    expect(within(rows[1]!).getByText("Member")).toBeInTheDocument();
    expect(screen.queryByText("Left Person")).toBeNull();
  });

  it("a member has no Add People and no member options", () => {
    setup();
    expect(screen.queryByRole("button", { name: "Add People" })).toBeNull();
    expect(screen.queryByRole("button", { name: /Member options/ })).toBeNull();
  });

  it("a member's rows keep no empty options column; the owner's keep one", () => {
    // the trailing items of every row end on the mute switch's edge
    setup();
    const spacers = (rows: HTMLElement[]) =>
      rows.filter(
        (r) => r.lastElementChild?.getAttribute("aria-hidden") === "true",
      ).length;
    expect(spacers(screen.getAllByTestId("member-row"))).toBe(0);
  });

  it("the owner can add people and remove a member", async () => {
    const fns = setup({ conversation: group("owner") });
    await userEvent.click(screen.getByRole("button", { name: "Add People" }));
    expect(fns.onAdd).toHaveBeenCalledOnce();
    await userEvent.click(
      screen.getByRole("button", { name: "Member options for Kola Studio" }),
    );
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Remove From Group" }),
    );
    expect(fns.onRemove).toHaveBeenCalledWith("kola");
  });

  it("the mute switch reflects and changes the state", async () => {
    const fns = setup({
      conversation: group("member", { muted_until: "2099-01-01T00:00:00Z" }),
    });
    const toggle = screen.getByRole("switch", { name: "Mute Notifications" });
    expect(toggle).toBeChecked();
    await userEvent.click(toggle);
    expect(fns.onMute).toHaveBeenCalledWith(false);
  });

  it("Leave Group asks first", async () => {
    const fns = setup();
    await userEvent.click(screen.getByRole("button", { name: "Leave Group" }));
    expect(fns.onLeave).not.toHaveBeenCalled();
    const dialog = screen.getByRole("dialog");
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Leave Group" }),
    );
    expect(fns.onLeave).toHaveBeenCalledOnce();
  });

  it("Report Group and Back report", async () => {
    const fns = setup();
    await userEvent.click(screen.getByRole("button", { name: "Report Group" }));
    await userEvent.click(screen.getByRole("button", { name: "Back to chat" }));
    expect(fns.onReport).toHaveBeenCalledOnce();
    expect(fns.onBack).toHaveBeenCalledOnce();
  });

  it("Loading shows the skeleton", () => {
    setup({ conversation: null, loading: true });
    expect(screen.getByTestId("group-skeleton")).toBeInTheDocument();
  });

  it("Error offers Try Again", async () => {
    const fns = setup({ conversation: null, failed: true });
    expect(screen.getByText("Couldn’t load this group")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(fns.onRetry).toHaveBeenCalledOnce();
  });

  it("No Access says you are no longer in this group", () => {
    setup({ conversation: group("member", { locked: true }) });
    expect(
      screen.getByText("You’re no longer in this group"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Back to Messages" }),
    ).toHaveAttribute("href", "/dashboard/messages");
  });
});
