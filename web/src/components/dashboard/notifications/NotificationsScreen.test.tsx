// Notifications on the web: Report Sent promises "We will review this ...
// and let you know what we decide", and this is where the decision shows.
// New and Earlier, the visit marks them read, rows open what they name, and
// the loading, empty and error states.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Notification } from "@/models";
import { notificationsRepo } from "@/models/repositories/notifications-repo";
import { NotificationsScreen, notificationHref } from "./NotificationsScreen";

const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));
vi.mock("@/models/repositories/notifications-repo", () => ({
  notificationsRepo: { list: vi.fn(), markRead: vi.fn() },
}));

const list = vi.mocked(notificationsRepo.list);
const markRead = vi.mocked(notificationsRepo.markRead);

const note = (over: Partial<Notification>): Notification => ({
  id: "n1",
  account_id: "me",
  kind: "like",
  payload_ref: "post-1",
  text: "amara.designs liked your look",
  actor: { username: "amara.designs", avatar_url: null },
  thumb_url: null,
  read_at: null,
  created_at: new Date().toISOString(),
  ...over,
});

beforeEach(() => {
  list.mockReset();
  markRead.mockReset();
  markRead.mockResolvedValue(undefined);
  push.mockReset();
});

describe("NotificationsScreen", () => {
  it("shows a report decision under New, as a line that opens nothing, and the visit marks it read", async () => {
    list.mockResolvedValue({
      items: [
        note({
          id: "r1",
          kind: "report_update",
          payload_ref: "rep-1",
          text: "The profile you reported broke no rules",
          actor: null,
        }),
        note({ id: "l1", read_at: "2026-12-01T10:00:00Z" }),
      ],
      next_cursor: null,
    });
    render(<NotificationsScreen />);
    const fresh = await screen.findByRole("region", { name: "New" });
    const decision = within(fresh).getByText(
      "The profile you reported broke no rules",
    );
    expect(decision.closest("button")).toBeNull();
    // The New group stays for the visit though the rows were marked read.
    await waitFor(() => expect(markRead).toHaveBeenCalledWith());
    expect(
      within(screen.getByRole("region", { name: "New" })).getByText(
        "The profile you reported broke no rules",
      ),
    ).toBeInTheDocument();
    // The rows keep their dots for the visit, as the app does.
    expect(
      within(screen.getByRole("region", { name: "New" })).getByTestId(
        "unread-dot",
      ),
    ).toBeInTheDocument();

    const earlier = screen.getByRole("region", { name: "Earlier" });
    await userEvent.click(within(earlier).getByRole("button"));
    expect(push).toHaveBeenCalledWith("/p/post-1");
  });

  it("opens each kind where it points", () => {
    expect(notificationHref(note({ kind: "follow" }))).toBe(
      "/dashboard/amara.designs",
    );
    expect(
      notificationHref(note({ kind: "quote", payload_ref: "ord-1" })),
    ).toBe("/dashboard/orders/ord-1");
    expect(notificationHref(note({ kind: "payout" }))).toBe(
      "/dashboard/earnings",
    );
    expect(notificationHref(note({ kind: "report_update" }))).toBeNull();
  });

  it("an empty list is caught up and leads back to the feed", async () => {
    list.mockResolvedValue({ items: [], next_cursor: null });
    render(<NotificationsScreen />);
    expect(await screen.findByText("You're all caught up")).toBeInTheDocument();
    expect(markRead).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole("button", { name: "Back to feed" }));
    expect(push).toHaveBeenCalledWith("/dashboard");
  });

  it("a failed read says so and tries again", async () => {
    list.mockRejectedValueOnce(new Error("offline"));
    list.mockResolvedValueOnce({ items: [note({})], next_cursor: null });
    render(<NotificationsScreen />);
    expect(
      await screen.findByText("Couldn't load notifications"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(
      await screen.findByText("liked your look", { exact: false }),
    ).toBeInTheDocument();
  });
});
