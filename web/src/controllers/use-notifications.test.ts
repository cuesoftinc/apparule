// Every mounted notifications controller hears a markAllRead: the rail's dot
// clears the moment the Notifications screen marks the visit read.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { notificationsRepo } from "@/models/repositories/notifications-repo";
import { useNotifications } from "./use-notifications";

vi.mock("@/models/repositories/notifications-repo", () => ({
  notificationsRepo: { list: vi.fn(), markRead: vi.fn() },
}));

const list = vi.mocked(notificationsRepo.list);

beforeEach(() => {
  list.mockReset();
  vi.mocked(notificationsRepo.markRead).mockResolvedValue(undefined);
  list.mockResolvedValue({
    items: [
      {
        id: "r1",
        account_id: "me",
        kind: "report_update",
        payload_ref: "rep-1",
        text: "We acted on the post you reported",
        actor: null,
        thumb_url: null,
        read_at: null,
        created_at: "2026-12-08T09:00:00Z",
      },
    ],
    next_cursor: null,
  });
});

describe("useNotifications", () => {
  it("a visit that marks all read clears the other instances' dot", async () => {
    const { result: rail } = renderHook(() => useNotifications());
    const { result: page } = renderHook(() => useNotifications());
    await waitFor(() => expect(rail.current.unreadCount).toBe(1));
    await waitFor(() => expect(page.current.unreadCount).toBe(1));
    await act(() => page.current.markAllRead());
    expect(page.current.unreadCount).toBe(0);
    expect(rail.current.unreadCount).toBe(0);
    // The page keeps what was new when it opened.
    expect(page.current.unreadAtLoad?.has("r1")).toBe(true);
  });
});
