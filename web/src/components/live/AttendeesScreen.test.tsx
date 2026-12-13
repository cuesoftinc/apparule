import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { attendee, event } from "./fixtures";

const attendees = vi.fn();
const get = vi.fn();
const follow = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: {
    attendees: (...a: unknown[]) => attendees(...a),
    get: (...a: unknown[]) => get(...a),
  },
  followRepo: { follow: (...a: unknown[]) => follow(...a), unfollow: vi.fn() },
}));

import { AttendeesScreen } from "./AttendeesScreen";

const people = () => [
  attendee("chidi", "Chidi Okafor"),
  attendee("nneka", "Nneka Obi", { designer: true, city: "Abuja" }),
  attendee("tunde", "Tunde Bello", { city: "Ibadan" }),
  attendee("zainab", "Zainab Musa", {
    designer: true,
    followed: true,
    city: "Kano",
  }),
];

const renderScreen = () =>
  render(
    <ToastProvider>
      <AttendeesScreen id="evt-1" />
    </ToastProvider>,
  );

beforeEach(() => {
  attendees
    .mockReset()
    .mockResolvedValue({ items: people(), next_cursor: null });
  get.mockReset().mockResolvedValue(event({ is_host: true }));
  follow.mockReset().mockResolvedValue(undefined);
});

describe("AttendeesScreen as a guest", () => {
  it("reads names and avatars and offers no Follow, which only the host's list knows", async () => {
    get.mockResolvedValue(
      event({
        is_host: false,
        guest_list_visible: true,
        can_see_guest_list: true,
      }),
    );
    attendees.mockResolvedValue({
      items: [
        {
          ...attendee("nneka", "Nneka Obi", { designer: true }),
          city: undefined,
        },
      ],
      next_cursor: null,
    });
    renderScreen();
    const rows = await screen.findAllByTestId("attendee-row");
    expect(rows).toHaveLength(1);
    expect(rows[0]).toHaveTextContent("Nneka Obi");
    expect(rows[0]).toHaveTextContent("Designer");
    expect(screen.queryByRole("button", { name: /^Follow/ })).toBeNull();
  });
});

describe("AttendeesScreen", () => {
  it("lists the guests with their city and role and the counts on the chips", async () => {
    renderScreen();
    const rows = await screen.findAllByTestId("attendee-row");
    expect(rows).toHaveLength(4);
    expect(rows[0]).toHaveTextContent("Chidi Okafor");
    expect(rows[0]).toHaveTextContent("Lagos · Shopper");
    expect(rows[1]).toHaveTextContent("Abuja · Designer");
    expect(
      await screen.findByRole("button", { name: "Going 128" }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(
      screen.getByRole("button", { name: "Interested 342" }),
    ).toBeVisible();
    expect(attendees).toHaveBeenCalledWith("evt-1", "going");
  });

  it("offers Follow only on a designer the host doesn't follow yet, and it sticks", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findAllByTestId("attendee-row");
    expect(screen.getAllByRole("button", { name: /^Follow / })).toHaveLength(1);
    await user.click(screen.getByRole("button", { name: "Follow Nneka Obi" }));
    expect(follow).toHaveBeenCalledWith("nneka");
    await waitFor(() =>
      expect(screen.queryByRole("button", { name: /^Follow / })).toBeNull(),
    );
  });

  it("Interested reads the other list", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findAllByTestId("attendee-row");
    await user.click(screen.getByRole("button", { name: /^Interested/ }));
    await waitFor(() =>
      expect(attendees).toHaveBeenLastCalledWith("evt-1", "interested"),
    );
  });

  it("search narrows by name or city and says when nothing matches", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findAllByTestId("attendee-row");
    const field = screen.getByRole("searchbox", { name: "Search attendees" });
    await user.type(field, "ibadan");
    expect(screen.getAllByTestId("attendee-row")).toHaveLength(1);
    await user.clear(field);
    await user.type(field, "zzz");
    expect(screen.getByText("No attendees match")).toBeVisible();
  });

  it("the filter button opens the role chips and narrows the list", async () => {
    const user = userEvent.setup();
    renderScreen();
    await screen.findAllByTestId("attendee-row");
    const toggle = screen.getByRole("button", { name: "Filter attendees" });
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    await user.click(toggle);
    expect(toggle).toHaveAttribute("aria-expanded", "true");
    await user.click(screen.getByRole("button", { name: "Designers" }));
    expect(screen.getAllByTestId("attendee-row")).toHaveLength(2);
    await user.click(screen.getByRole("button", { name: "Shoppers" }));
    expect(screen.getAllByTestId("attendee-row")).toHaveLength(2);
  });

  it("an empty list offers Share Event, which copies the link", async () => {
    const user = userEvent.setup();
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText },
      configurable: true,
    });
    attendees.mockResolvedValue({ items: [], next_cursor: null });
    renderScreen();
    expect(await screen.findByText("No one has said Going yet")).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Share Event" }));
    expect(writeText).toHaveBeenCalledWith(`${window.location.origin}/e/evt-1`);
    expect(await screen.findByText("Link copied")).toBeVisible();
  });

  it("anyone but the host is told the event isn't available", async () => {
    attendees.mockRejectedValue(new ApiError("not_found", "x", 404));
    renderScreen();
    const view = await screen.findByText("This event isn't available");
    expect(view).toBeVisible();
    expect(
      within(screen.getByTestId("attendees")).queryByRole("searchbox"),
    ).toBeNull();
  });
});
