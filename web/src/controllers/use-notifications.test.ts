// Notifications controller: a new parent approval notice reads the account
// again, so Settings and the hold show the parent's answer at once.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { Notification, NotificationKind } from "@/models";

const list = vi.fn();
const dismissRepo = vi.fn();
vi.mock("@/models/repositories/notifications-repo", () => ({
  notificationsRepo: {
    list: (...a: unknown[]) => list(...a),
    markRead: vi.fn().mockResolvedValue(undefined),
    dismiss: (...a: unknown[]) => dismissRepo(...a),
  },
}));
vi.mock("@/models/repositories/posts-repo", () => ({ postsRepo: {} }));
const refreshAccount = vi.fn().mockResolvedValue(undefined);
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ refreshAccount }),
}));

import { announceBlockChange } from "./block-events";
import { useNotifications } from "./use-notifications";

function notice(
  id: string,
  kind: NotificationKind,
  read_at: string | null,
  created_at = "2026-12-08T10:00:00Z",
): Notification {
  return {
    id,
    account_id: "acc-teen",
    kind,
    payload_ref: "teen",
    text: "",
    actor: null,
    thumb_url: null,
    read_at,
    created_at,
  };
}

beforeEach(() => {
  list.mockReset();
  dismissRepo.mockReset();
  refreshAccount.mockClear();
});

describe("useNotifications parent approval notices", () => {
  it.each([
    "parent_consent_approved",
    "parent_consent_declined",
    "parent_consent_expired",
  ] as const)(
    "an unread %s notice reads the account again once",
    async (kind) => {
      list.mockResolvedValue({ items: [notice("n1", kind, null)] });
      const { result, rerender } = renderHook(() => useNotifications());
      await waitFor(() => expect(result.current.loading).toBe(false));
      await waitFor(() => expect(refreshAccount).toHaveBeenCalledTimes(1));
      rerender();
      expect(refreshAccount).toHaveBeenCalledTimes(1);
    },
  );

  it("a read notice, or any other kind, leaves the account alone", async () => {
    list.mockResolvedValue({
      items: [
        notice("n1", "parent_consent_approved", "2026-12-08T11:00:00Z"),
        notice("n2", "like", null, "2026-12-08T12:00:00Z"),
      ],
    });
    const { result } = renderHook(() => useNotifications());
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(result.current.notifications).toHaveLength(2);
    expect(refreshAccount).not.toHaveBeenCalled();
  });
});

describe("useNotifications on a block", () => {
  it("drops the blocked person's activity and keeps this visit's new rows", async () => {
    const actor = (username: string) => ({
      id: `acc-${username}`,
      username,
      display_name: username,
      avatar_url: null,
    });
    const theirs = {
      ...notice("n1", "like", null),
      actor: actor("kente.house"),
    } as Notification;
    const decision = notice("n2", "report_update", null);
    list.mockResolvedValueOnce({ items: [theirs, decision] });
    const { result } = renderHook(() => useNotifications());
    await waitFor(() => expect(result.current.notifications).toHaveLength(2));
    await act(() => result.current.markVisited());

    // The server now hides the blocked account and has every row read.
    list.mockResolvedValueOnce({
      items: [{ ...decision, read_at: "2026-12-08T12:00:00Z" }],
    });
    await act(async () =>
      announceBlockChange({ username: "kente.house", blocked: true }),
    );
    await waitFor(() =>
      expect(result.current.notifications.map((n) => n.id)).toEqual(["n2"]),
    );
    expect(result.current.notifications[0]!.read_at).toBeNull();
  });
});

describe("useNotifications dismiss", () => {
  it("a dismissed row leaves the list at once and the API is asked", async () => {
    list.mockResolvedValue({
      items: [notice("n1", "like", null), notice("n2", "follow", null)],
    });
    dismissRepo.mockResolvedValue(undefined);
    const { result } = renderHook(() => useNotifications());
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(() => result.current.dismiss("n1"));
    expect(dismissRepo).toHaveBeenCalledWith("n1");
    expect(result.current.notifications.map((n) => n.id)).toEqual(["n2"]);
  });

  it("a failed dismiss reads the list again, so the row returns, and says so", async () => {
    const rows = [
      notice("n1", "like", null, "2026-12-09T10:00:00Z"),
      notice("n2", "follow", null, "2026-12-08T10:00:00Z"),
    ];
    list.mockResolvedValue({ items: rows });
    dismissRepo.mockRejectedValue(new Error("offline"));
    const { result } = renderHook(() => useNotifications());
    await waitFor(() => expect(result.current.loading).toBe(false));
    await act(async () => {
      await expect(result.current.dismiss("n1")).rejects.toThrow("offline");
    });
    await waitFor(() =>
      expect(result.current.notifications.map((n) => n.id)).toEqual([
        "n1",
        "n2",
      ]),
    );
  });
});

describe("useNotifications paging", () => {
  it("loads page one, then the next page with no duplicate, and retries a failed one", async () => {
    list
      .mockResolvedValueOnce({
        items: [notice("n1", "like", null), notice("n2", "like", null)],
        next_cursor: "c2",
      })
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce({
        items: [notice("n2", "like", null), notice("n3", "follow", null)],
        next_cursor: null,
      });
    const { result } = renderHook(() => useNotifications());
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(list).toHaveBeenCalledWith();
    expect(result.current.hasMore).toBe(true);

    act(() => result.current.loadMore());
    await waitFor(() => expect(result.current.loadMoreFailed).toBe(true));

    act(() => result.current.loadMore());
    await waitFor(() => expect(result.current.hasMore).toBe(false));
    expect(list).toHaveBeenLastCalledWith("c2");
    expect(result.current.notifications.map((n) => n.id)).toEqual([
      "n1",
      "n2",
      "n3",
    ]);
  });

  it("a return to the tab reads page one again and keeps the loaded pages", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    try {
      list
        .mockResolvedValueOnce({
          items: [notice("n1", "like", null)],
          next_cursor: "c2",
        })
        .mockResolvedValueOnce({
          items: [notice("n2", "follow", null)],
          next_cursor: null,
        });
      const { result } = renderHook(() => useNotifications());
      await waitFor(() => expect(result.current.loading).toBe(false));
      act(() => result.current.loadMore());
      await waitFor(() => expect(result.current.notifications).toHaveLength(2));

      list.mockResolvedValueOnce({
        items: [notice("n0", "like", null), notice("n1", "like", null)],
        next_cursor: "c2",
      });
      vi.setSystemTime(Date.now() + 60_000);
      await act(async () => {
        document.dispatchEvent(new Event("visibilitychange"));
      });
      await waitFor(() =>
        expect(result.current.notifications.map((n) => n.id)).toEqual([
          "n0",
          "n1",
          "n2",
        ]),
      );
    } finally {
      vi.useRealTimers();
    }
  });
});
