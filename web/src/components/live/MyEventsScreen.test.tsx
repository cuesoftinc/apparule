import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { aspectOf, columnsOf } from "@/components/ui/test-layout";
import { event } from "./fixtures";

vi.mock("next/image", () => ({
  default: (props: { alt: string }) => <span aria-label={props.alt} />,
}));
const list = vi.fn();
const update = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: {
    list: (...a: unknown[]) => list(...a),
    update: (...a: unknown[]) => update(...a),
    remove: vi.fn(),
  },
}));
const account = vi.hoisted(() => ({
  current: {} as Record<string, unknown>,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: account.current }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

import { MyEventsScreen } from "./MyEventsScreen";

const mine = () => [
  event({ id: "pub", title: "Published Night" }),
  event({ id: "draft", title: "Draft Night", status: "draft", is_host: true }),
  event({
    id: "old",
    title: "Old Night",
    ends_at: "2020-01-01T00:00:00Z",
    starts_at: "2019-12-31T20:00:00Z",
  }),
  event({ id: "off", title: "Off Night", status: "cancelled" }),
];

beforeEach(() => {
  account.current = {
    designer: { enabled: false },
    roles: ["organiser"],
    age_band: "18_plus",
  };
  list.mockReset().mockResolvedValue({ items: mine(), next_cursor: null });
  update.mockReset();
});

describe("MyEventsScreen", () => {
  it("asks only for the host's own events and opens on Published", async () => {
    render(<MyEventsScreen />);
    const cards = await screen.findAllByTestId("my-event");
    expect(list).toHaveBeenCalledWith({ mine: true });
    expect(cards).toHaveLength(1);
    expect(cards[0]).toHaveTextContent("Published Night");
    expect(cards[0]).toHaveAttribute("data-badge", "Published");
    expect(
      within(cards[0]!).getByRole("link", { name: "Edit" }),
    ).toHaveAttribute("href", "/dashboard/events/pub/edit");
    expect(
      within(cards[0]!).getByRole("link", { name: "Tickets" }),
    ).toHaveAttribute("href", "/dashboard/events/pub/tickets");
  });

  it("switches between drafts and past events", async () => {
    const user = userEvent.setup();
    render(<MyEventsScreen />);
    await screen.findAllByTestId("my-event");
    await user.click(screen.getByRole("button", { name: "Drafts" }));
    expect(screen.getByTestId("my-event")).toHaveTextContent("Draft Night");
    expect(screen.getByTestId("my-event")).toHaveAttribute(
      "data-badge",
      "Draft",
    );
    await user.click(screen.getByRole("button", { name: "Past" }));
    const past = screen.getAllByTestId("my-event");
    expect(past.map((c) => c.getAttribute("data-badge")).sort()).toEqual([
      "Cancelled",
      "Ended",
    ]);
  });

  it("publishes a draft from its card", async () => {
    const user = userEvent.setup();
    update.mockResolvedValue(event({ id: "draft", title: "Draft Night" }));
    render(<MyEventsScreen />);
    await screen.findAllByTestId("my-event");
    await user.click(screen.getByRole("button", { name: "Drafts" }));
    await user.click(screen.getByRole("button", { name: "Publish" }));
    await waitFor(() =>
      expect(update).toHaveBeenCalledWith("draft", { status: "published" }),
    );
    await waitFor(() =>
      expect(screen.queryByTestId("my-event")).not.toBeInTheDocument(),
    );
  });

  it("opens on Drafts when nothing is published yet", async () => {
    list.mockResolvedValue({
      items: [event({ id: "d", title: "Only Draft", status: "draft" })],
      next_cursor: null,
    });
    render(<MyEventsScreen />);
    expect(await screen.findByTestId("my-event")).toHaveTextContent(
      "Only Draft",
    );
  });

  it("loads as 3:4 tiles in the grid it fills, same count of columns and shape", async () => {
    let resolve: (v: unknown) => void = () => undefined;
    list.mockReturnValue(new Promise((r) => (resolve = r)));
    render(<MyEventsScreen />);
    const skeleton = screen.getByTestId("my-events-skeleton");
    const skeletonGrid = within(skeleton).getByRole("list");
    const skeletonAspect = aspectOf(
      within(skeleton).getAllByTestId("my-event-skeleton")[0]!,
    );
    const skeletonColumns = columnsOf(skeletonGrid);
    expect(skeletonAspect).toBe("aspect-[129.667/172]");
    resolve({ items: mine(), next_cursor: null });
    const cards = await screen.findAllByTestId("my-event");
    const grid = cards[0]!.closest('[role="list"]');
    expect(columnsOf(grid)).toEqual(skeletonColumns);
    expect(aspectOf(cards[0]!)).toBe(skeletonAspect);
    expect(screen.getByTestId("my-events")).toHaveAttribute(
      "data-state",
      "ready",
    );
  });

  it("says plainly when the list fails, and tries again", async () => {
    const user = userEvent.setup();
    list.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    render(<MyEventsScreen />);
    expect(await screen.findByText("Couldn't load your events")).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("my-event")).toBeVisible();
  });

  it("explains quietly to a shopper and to an account under 18", () => {
    account.current = { designer: { enabled: false }, roles: [] };
    const { unmount } = render(<MyEventsScreen />);
    expect(
      screen.getByText("Events are for organisers and designers"),
    ).toBeVisible();
    unmount();
    account.current = {
      designer: { enabled: true },
      roles: ["organiser"],
      age_band: "13_17",
    };
    render(<MyEventsScreen />);
    expect(
      screen.getByText("Hosting is for accounts aged 18 and over"),
    ).toBeVisible();
  });
});
