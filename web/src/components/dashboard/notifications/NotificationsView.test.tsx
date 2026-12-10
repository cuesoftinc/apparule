// Notifications page: New over Earlier, read on open with this visit's
// snapshot kept, the post pane beside the list from 880 and the dialog
// under it, order rows open the order, empty and error centre.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Notification } from "@/models";
import { fixtureNotification } from "@/components/ui/fixtures";

const push = vi.fn();
const markVisited = vi.fn().mockResolvedValue(undefined);
const followBack = vi.fn().mockResolvedValue(undefined);
const dismiss = vi.fn().mockResolvedValue(undefined);
const reload = vi.fn();
let state: {
  notifications: Notification[];
  loading: boolean;
  error: string | null;
};
let wide = true;

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));
vi.mock("@/controllers/use-notifications", () => ({
  useNotifications: () => ({
    ...state,
    reload,
    markVisited,
    dismiss,
    followBack,
  }),
}));
vi.mock("@/controllers/use-post", () => ({
  usePost: (id: string) => ({
    post: null,
    loading: true,
    error: null,
    retry: vi.fn(),
    toggleLike: vi.fn(),
    toggleSave: vi.fn(),
    toggleRepost: vi.fn(),
    share: vi.fn(),
    id,
  }),
}));
vi.mock("@/components/reels/use-media-query", () => ({
  useMediaQuery: () => wide,
}));
vi.mock("../toast-context", () => ({
  useToasts: () => ({ showToast: vi.fn() }),
}));
vi.mock("../post/PostDialog", () => ({
  PostDialog: ({ postId }: { postId: string | null }) =>
    postId ? <div data-testid="post-dialog">{postId}</div> : null,
}));

import { NotificationsView } from "./NotificationsView";

const n = (over: Partial<Notification>): Notification => ({
  ...fixtureNotification,
  ...over,
});

const ROWS = [
  n({
    id: "a",
    kind: "like",
    payload_ref: "post-1",
    text: "ada.eze liked your post",
    actor: { username: "ada.eze", avatar_url: null },
  }),
  n({ id: "b", kind: "quote", payload_ref: "req-9", read_at: "2026-12-01" }),
  n({
    id: "c",
    kind: "comment",
    payload_ref: "post-2",
    text: "maisonbisi commented",
    actor: { username: "maisonbisi", avatar_url: null },
    read_at: "2026-12-01",
  }),
];

describe("NotificationsView", () => {
  beforeEach(() => {
    push.mockReset();
    markVisited.mockClear();
    dismiss.mockClear();
    state = { notifications: ROWS, loading: false, error: null };
    wide = true;
  });

  it("groups New over Earlier and marks the visit read once", async () => {
    render(<NotificationsView />);
    expect(
      screen.getByRole("heading", { level: 1, name: "Notifications" }),
    ).toBeInTheDocument();
    const list = screen.getByTestId("notifications-list");
    const heads = within(list)
      .getAllByRole("heading", { level: 2 })
      .map((h) => h.textContent);
    expect(heads).toEqual(["New", "Earlier"]);
    await waitFor(() => expect(markVisited).toHaveBeenCalledOnce());
  });

  it("from 880 the first post row is open beside the list, a row swaps it", async () => {
    render(<NotificationsView />);
    const open = () => document.querySelectorAll('[aria-current="true"]');
    expect(open()).toHaveLength(1);
    expect(open()[0]).toHaveTextContent("ada.eze");
    await userEvent.click(screen.getByText("maisonbisi"));
    expect(open()).toHaveLength(1);
    expect(open()[0]).toHaveTextContent("maisonbisi");
    expect(screen.queryByTestId("post-dialog")).toBeNull();
  });

  it("with no row that opens a post there is no pane and no dead-end prompt", () => {
    state = { notifications: [ROWS[1]!], loading: false, error: null };
    render(<NotificationsView />);
    expect(screen.queryByTestId("notifications-pane")).toBeNull();
    expect(screen.queryByText(/select a notification/i)).toBeNull();
    expect(screen.getByTestId("notifications-frame")).toHaveAttribute(
      "data-paneless",
      "true",
    );
  });

  it("loading keeps the New head so the rows load in place", () => {
    state = { notifications: [], loading: true, error: null };
    render(<NotificationsView />);
    expect(screen.getByTestId("notifications-list")).toHaveTextContent("New");
    expect(screen.getByTestId("notifications-pane")).toBeInTheDocument();
  });

  it("under 880 a post row opens the post dialog", async () => {
    wide = false;
    render(<NotificationsView />);
    await userEvent.click(screen.getByText("ada.eze"));
    expect(screen.getByTestId("post-dialog")).toHaveTextContent("post-1");
  });

  it("a row's Clear control dismisses that row only", async () => {
    render(<NotificationsView />);
    const clears = screen.getAllByRole("button", {
      name: "Clear notification",
    });
    expect(clears).toHaveLength(ROWS.length);
    await userEvent.click(clears[1]!);
    expect(dismiss).toHaveBeenCalledExactlyOnceWith("b");
    expect(push).not.toHaveBeenCalled();
  });

  it("an order row opens the order", async () => {
    render(<NotificationsView />);
    await userEvent.click(screen.getByText(/started work/));
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-9");
  });

  it("empty and error centre in the state area", () => {
    state = { notifications: [], loading: false, error: null };
    const { unmount } = render(<NotificationsView />);
    expect(document.querySelector("[data-page-state]")).toHaveTextContent(
      "No notifications yet",
    );
    unmount();
    markVisited.mockClear();
    state = { notifications: [], loading: false, error: "boom" };
    render(<NotificationsView />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t load notifications",
    );
    expect(markVisited).not.toHaveBeenCalled();
  });

  it("a parent approval notice opens Parent Approval, beside the post pane", async () => {
    const notice = n({
      id: "p",
      kind: "parent_consent_approved",
      payload_ref: "tobi.makes",
      text: "Your parent or guardian approved your account.",
      actor: null,
      thumb_url: null,
    });
    state = { notifications: [notice, ...ROWS], loading: false, error: null };
    render(<NotificationsView />);
    const row = document.querySelector('[data-kind="parent_consent_approved"]');
    expect(row).not.toBeNull();
    expect(within(row as HTMLElement).getByTestId("notice-icon")).toBeTruthy();
    await userEvent.click(screen.getByText(notice.text));
    expect(push).toHaveBeenCalledWith("/dashboard/settings/parent-approval");
    expect(document.querySelectorAll('[aria-current="true"]')).toHaveLength(1);
  });
});
