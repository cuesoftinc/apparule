import { expectGlyph } from "@/components/ui/test-glyph";
import { Calendar } from "@/components/icons";
import { describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Load } from "@/controllers/use-load";
import type { EventItem } from "@/models/entities/live";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { EventDetail } from "./EventDetail";
import { eventRowLine } from "./live-format";
import { event, kola } from "./fixtures";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));
const fileReport = vi.fn();
const block = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: (...a: unknown[]) => block(...a),
  },
}));

const tiers = vi.fn();
vi.mock("@/models/repositories/ticketing-repo", () => ({
  ticketsRepo: { tiers: (...a: unknown[]) => tiers(...a) },
}));

const ready = (e: EventItem | null): Load<EventItem | null> => ({
  status: "ready",
  data: e,
});

function setup(state: Load<EventItem | null>, handlers = {}) {
  const props = {
    state,
    onRetry: vi.fn(),
    onRsvp: vi.fn(),
    onFollow: vi.fn(),
    failure: null,
    ...handlers,
  };
  render(
    <ToastProvider>
      <EventDetail {...props} />
    </ToastProvider>,
  );
  return props;
}

const BEFORE = "2000-01-01T00:00:00Z";

describe("EventDetail", () => {
  it("hides the Press Kit from a visitor while the host has not published it", () => {
    setup(
      ready(
        event({
          starts_at: "2099-12-05T18:00:00Z",
          is_host: false,
          press_kit_published: false,
        }),
      ),
    );
    expect(screen.queryByRole("link", { name: "Press Kit" })).toBeNull();
  });

  it("shows a visitor the Press Kit once the host published it", () => {
    setup(
      ready(
        event({
          starts_at: "2099-12-05T18:00:00Z",
          is_host: false,
          press_kit_published: true,
        }),
      ),
    );
    expect(screen.getByRole("link", { name: "Press Kit" })).toBeVisible();
  });

  it("leaves the Add to Calendar button in the flow, never pinned over the page", () => {
    setup(ready(event({ starts_at: "2099-12-05T18:00:00Z" })));
    expect(screen.getByTestId("event-foot").className).not.toMatch(/sticky/);
  });

  it("always gives the host the Press Kit", () => {
    setup(ready(event({ starts_at: "2099-12-05T18:00:00Z", is_host: true })));
    expect(screen.getByRole("link", { name: "Press Kit" })).toBeVisible();
  });

  it("draws the upcoming event with its lines, the answer chips and Add to Calendar", () => {
    setup(ready(event({ starts_at: "2099-12-05T18:00:00Z" })));
    expect(
      screen.getByRole("heading", { level: 2, name: "Ankara Night Market" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Hosted by Kola Studio")).toBeInTheDocument();
    expect(screen.getByText(/Sat 5 Dec 2099 · 7:00 PM/)).toBeInTheDocument();
    expect(screen.getByText("Landmark Centre, Lagos")).toBeInTheDocument();
    expect(screen.getByText("128 going · 342 interested")).toBeInTheDocument();
    expect(screen.getByText("Host · Lagos")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Add to Calendar" }),
    ).toBeEnabled();
    expect(screen.getByTestId("event-detail")).toHaveAttribute(
      "data-phase",
      "upcoming",
    );
  });

  it("an answer chip and Follow call back with the event", async () => {
    const user = userEvent.setup();
    const e = event();
    const props = setup(ready(e));
    await user.click(screen.getByRole("button", { name: "Going" }));
    expect(props.onRsvp).toHaveBeenCalledWith(e, "going");
    await user.click(screen.getByRole("button", { name: "Follow" }));
    expect(props.onFollow).toHaveBeenCalledWith(e, true);
  });

  it("marks the answer given and the host followed", () => {
    setup(
      ready(event({ my_rsvp: { state: "interested" }, host_followed: true })),
    );
    expect(screen.getByRole("button", { name: "Interested" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(screen.getByRole("button", { name: "Following" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
  });

  it("shows why an answer did not save", () => {
    setup(ready(event()), { failure: "Couldn't save your answer" });
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn't save your answer",
    );
  });

  it("Add to Calendar saves the file and says so", async () => {
    const user = userEvent.setup();
    const create = vi.fn(() => "blob:ics");
    const revoke = vi.fn();
    Object.assign(URL, { createObjectURL: create, revokeObjectURL: revoke });
    const click = vi
      .spyOn(HTMLAnchorElement.prototype, "click")
      .mockImplementation(() => undefined);
    setup(ready(event()));
    await user.click(screen.getByRole("button", { name: "Add to Calendar" }));
    expect(create).toHaveBeenCalledTimes(1);
    expect(click).toHaveBeenCalled();
    expect(
      await screen.findByText("Added to your calendar"),
    ).toBeInTheDocument();
    click.mockRestore();
  });

  it("Live: Watch Live opens the room and the banner counts the people", () => {
    setup(
      ready(
        event({
          starts_at: BEFORE,
          ends_at: "2099-01-01T00:00:00Z",
          live: {
            stream_id: "live-1",
            status: "live",
            started_at: "2099-12-05T18:02:00Z",
            viewers: 1200,
          },
        }),
      ),
    );
    expect(screen.getByRole("link", { name: "Watch Live" })).toHaveAttribute(
      "href",
      "/dashboard/live/live-1",
    );
    expect(screen.getByText("Live now · Started 7:02 PM")).toBeInTheDocument();
    expect(screen.getByText("128 going · 1.2k watching")).toBeInTheDocument();
    expect(screen.getByTestId("event-banner")).toHaveTextContent(
      "1.2k people are watching the runway show.",
    );
    expect(screen.queryByRole("button", { name: "Going" })).toBeNull();
  });

  it("Ended: Watch Replay opens the replay itself when the event has one", () => {
    setup(
      ready(
        event({
          starts_at: BEFORE,
          ends_at: "2000-01-01T03:00:00Z",
          live: { stream_id: "s1", status: "ended", replay_post_id: "rp1" },
        }),
      ),
    );
    expect(screen.getByRole("link", { name: "Watch Replay" })).toHaveAttribute(
      "href",
      "/p/rp1",
    );
  });

  it("Ended: Watch Replay, who went, and no answer chips", () => {
    setup(ready(event({ starts_at: BEFORE, ends_at: "2000-01-01T03:00:00Z" })));
    expect(screen.getByRole("link", { name: "Watch Replay" })).toHaveAttribute(
      "href",
      "/dashboard/live?show=replays",
    );
    expect(screen.getByText("128 went")).toBeInTheDocument();
    expect(screen.getByTestId("event-banner")).toHaveTextContent(
      "This event has ended",
    );
    expect(screen.queryByRole("button", { name: "Interested" })).toBeNull();
  });

  it("Cancelled: the banner names who cancelled, and Find Other Events replaces the button", () => {
    setup(ready(event({ status: "cancelled" })));
    expect(screen.getByTestId("event-banner")).toHaveTextContent(
      "Kola Studio cancelled it. Everyone who said Going was told.",
    );
    expect(screen.getByText("128 had said going")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Find Other Events" }),
    ).toHaveAttribute("href", "/dashboard/events");
  });

  it("the host sees the guest list instead of Follow", () => {
    setup(ready(event({ is_host: true })));
    expect(screen.getByRole("link", { name: "Guest List" })).toHaveAttribute(
      "href",
      "/dashboard/events/evt-1/attendees",
    );
    expect(screen.queryByRole("button", { name: "Follow" })).toBeNull();
  });

  it("a guest sees the Guest List row only when the host turned it on for them", () => {
    setup(
      ready(
        event({
          guest_list_visible: true,
          can_see_guest_list: true,
          my_rsvp: { state: "going" },
        }),
      ),
    );
    expect(screen.getByTestId("event-guest-list-link")).toHaveAttribute(
      "href",
      "/dashboard/events/evt-1/attendees",
    );
  });

  it("someone who cannot read the list sees the counts and no link", () => {
    setup(
      ready(event({ guest_list_visible: true, can_see_guest_list: false })),
    );
    expect(screen.queryByTestId("event-guest-list-link")).toBeNull();
    expect(screen.queryByRole("link", { name: /Guest List/ })).toBeNull();
  });

  it("no access reads in plain words with one way forward", () => {
    setup({ status: "denied", reason: "not_found" });
    expect(screen.getByText("This event isn't available")).toBeInTheDocument();
    expectGlyph(document.body, Calendar);
    expect(screen.getByRole("link", { name: "Browse Events" })).toHaveAttribute(
      "href",
      "/dashboard/events",
    );
  });

  it("Report then Block on the event leaves for the list, with the event as the block's source", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r1" });
    block.mockReset().mockResolvedValue(undefined);
    push.mockReset();
    const e = event({ starts_at: "2099-12-05T18:00:00Z" });
    setup(ready(e));
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    await userEvent.click(
      await screen.findByRole("button", {
        name: `Block ${kola.display_name}`,
      }),
    );
    await userEvent.click(
      within(
        screen.getByRole("dialog", { name: `Block ${kola.display_name}?` }),
      ).getByRole("button", { name: `Block ${kola.display_name}` }),
    );
    await waitFor(() => expect(push).toHaveBeenCalledWith("/dashboard/events"));
    expect(block).toHaveBeenCalledWith(kola.username, {
      kind: "event",
      id: e.id,
    });
    expect(
      await screen.findByText(`You blocked @${kola.username}`),
    ).toBeInTheDocument();
  });

  it("a staff event with no host draws without a host line, host row or crash", () => {
    setup(ready(event({ host: undefined })));
    expect(
      screen.getByRole("heading", { level: 2, name: "Ankara Night Market" }),
    ).toBeInTheDocument();
    expect(screen.queryByText(/Hosted by/)).not.toBeInTheDocument();
    expect(screen.queryByText(/Host ·/)).not.toBeInTheDocument();
    expect(eventRowLine(event({ host: undefined }))).not.toContain("undefined");
  });

  it("a host with no name puts no name in the cancelled or invite banner", () => {
    const unnamed = { ...kola, display_name: "" };
    setup(
      ready(
        event({
          status: "cancelled",
          host: unnamed,
          my_invite: { id: "i1", state: "pending" },
        }),
      ),
    );
    expect(screen.getByTestId("event-banner")).toHaveTextContent(
      "Everyone who said Going is told it was cancelled.",
    );
    expect(screen.queryByText(/cancelled it\./)).not.toBeInTheDocument();
    expect(screen.queryByText(/invited you\./)).not.toBeInTheDocument();
  });

  it("the back link on the cover leaves for the list", () => {
    setup(ready(event()));
    const back = screen.getByRole("link", { name: "Back to events" });
    expect(back).toHaveAttribute("href", "/dashboard/events");
    fireEvent.focus(back);
  });

  it("an event on sale offers its tickets, an event without tiers does not", async () => {
    tiers.mockResolvedValue({
      items: [
        {
          id: "t1",
          event_id: "evt-1",
          name: "General",
          price_minor: 1500,
          currency: "GBP",
          quantity: 10,
          sold: 0,
          remaining: 10,
        },
      ],
    });
    const { unmount } = render(
      <ToastProvider>
        <EventDetail
          state={ready(
            event({
              ticketing: {
                from_minor: 1500,
                currency: "GBP",
                sold_out: false,
                has_tiers: true,
              },
            }),
          )}
          onRetry={vi.fn()}
          onRsvp={vi.fn()}
          onFollow={vi.fn()}
          failure={null}
        />
      </ToastProvider>,
    );
    expect(await screen.findByTestId("ticket-panel")).toBeInTheDocument();
    expect(screen.queryByTestId("test-mode-note")).toBeNull();
    unmount();
    setup(ready(event({ ticketing: null })));
    expect(screen.queryByTestId("ticket-panel")).toBeNull();
  });

  it("shows the line-up, the host's tools to the host only, and the designer's invite", () => {
    setup(
      ready(
        event({
          lineup: [kola],
          is_host: true,
          my_invite: { id: "i1", state: "pending" },
        }),
      ),
    );
    expect(screen.getByTestId("lineup")).toHaveTextContent("Kola Studio");
    expect(screen.getByTestId("host-tools")).toBeVisible();
    expect(screen.getByTestId("invite-notice")).toBeVisible();
  });

  it("a visitor sees no host tools", () => {
    setup(ready(event()));
    expect(screen.queryByTestId("host-tools")).toBeNull();
  });
});
