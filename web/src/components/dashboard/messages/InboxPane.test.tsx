// Inbox pane: the rows, Requests banner, and every state of DM1 and DM2.
import { afterEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { InboxItem } from "@/models";
import { stubIntersection } from "@/components/ui/test-intersection";

afterEach(() => vi.unstubAllGlobals());

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { InboxPane, NoChatSelected, type InboxPaneProps } from "./InboxPane";

const at = (m: number) => new Date(Date.now() - m * 60_000).toISOString();
const item = (
  id: string,
  title: string,
  unread = 0,
  kind: InboxItem["kind"] = "direct",
): InboxItem => ({
  kind,
  id,
  title,
  unread,
  muted: false,
  participants: [],
  last_message: { preview: `Hello from ${title}`, at: at(5) },
});

const base: InboxPaneProps = {
  folder: "primary",
  onFolder: vi.fn(),
  items: [item("1", "Nneka Obi", 1), item("2", "Tunde Bello")],
  loading: false,
  error: false,
  hasMore: false,
  requestsUnread: false,
  query: "",
  onQuery: vi.fn(),
  unreadOnly: false,
  onUnreadOnly: vi.fn(),
  selectedId: null,
  onRetry: vi.fn(),
  onLoadMore: vi.fn(),
  onCompose: vi.fn(),
  bare: false,
};

describe("InboxPane", () => {
  it("shows the title, compose, search, both segments and the rows", () => {
    render(<InboxPane {...base} />);
    expect(
      screen.getByRole("heading", { name: "Messages" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "New message" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("searchbox", { name: "Search messages" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("tab", { name: "Primary", selected: true }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("tab", { name: "Requests", selected: false }),
    ).toBeInTheDocument();
    expect(within(screen.getByRole("list")).getAllByRole("link")).toHaveLength(
      2,
    );
  });

  it("compose, tabs and the unread filter report", async () => {
    const onCompose = vi.fn();
    const onFolder = vi.fn();
    const onUnreadOnly = vi.fn();
    render(
      <InboxPane
        {...base}
        onCompose={onCompose}
        onFolder={onFolder}
        onUnreadOnly={onUnreadOnly}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "New message" }));
    await userEvent.click(screen.getByRole("tab", { name: "Requests" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Show unread only" }),
    );
    expect(onCompose).toHaveBeenCalledOnce();
    expect(onFolder).toHaveBeenCalledWith("requests");
    expect(onUnreadOnly).toHaveBeenCalledWith(true);
  });

  it("the unread filter and the search narrow the list", () => {
    const { rerender } = render(<InboxPane {...base} unreadOnly />);
    // One conversation, and the phone's arrow back Home.
    const links = screen.getAllByRole("link");
    expect(links).toHaveLength(2);
    expect(screen.getByRole("link", { name: "Back to home" })).toHaveAttribute(
      "href",
      "/dashboard",
    );
    expect(screen.getByRole("searchbox")).toHaveAttribute(
      "placeholder",
      "Search unread messages",
    );
    rerender(<InboxPane {...base} query="tunde" />);
    expect(screen.getByText("Tunde Bello")).toBeInTheDocument();
    expect(screen.queryByText("Nneka Obi")).toBeNull();
    rerender(<InboxPane {...base} query="zzz" />);
    expect(screen.getByText("No conversations match")).toBeInTheDocument();
  });

  it("the selected row is marked", () => {
    render(<InboxPane {...base} selectedId="2" />);
    expect(screen.getByRole("link", { name: /Tunde Bello/ })).toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  it("Requests opens with the Keep payments in Apparule banner", () => {
    render(
      <InboxPane
        {...base}
        folder="requests"
        items={[item("3", "Tolu Adeyemi", 1)]}
      />,
    );
    expect(screen.getByText("Keep payments in Apparule")).toBeInTheDocument();
    expect(screen.getByText("Request")).toBeInTheDocument();
  });

  it("a dot on Requests shows while the other folder is open", () => {
    render(<InboxPane {...base} requestsUnread />);
    expect(
      within(screen.getByRole("tab", { name: "Requests" })).getByTestId(
        "unread-dot",
      ),
    ).toBeInTheDocument();
  });

  it("asks for the next page as the end of the list scrolls in", async () => {
    const watch = stubIntersection();
    const onLoadMore = vi.fn();
    render(<InboxPane {...base} hasMore onLoadMore={onLoadMore} />);
    await watch.enter();
    expect(onLoadMore).toHaveBeenCalledOnce();
  });

  it("a failed next page shows Try Again, which asks again", async () => {
    stubIntersection();
    const onLoadMore = vi.fn();
    render(
      <InboxPane {...base} hasMore loadMoreFailed onLoadMore={onLoadMore} />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onLoadMore).toHaveBeenCalledOnce();
  });
});

describe("NoChatSelected", () => {
  it("is the Your messages prompt with New Message", async () => {
    const onNew = vi.fn();
    render(<NoChatSelected onNew={onNew} />);
    expect(screen.getByText("Your messages")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "New Message" }));
    expect(onNew).toHaveBeenCalledOnce();
  });
});
