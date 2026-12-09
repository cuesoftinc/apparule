import { expectGlyph } from "@/components/ui/test-glyph";
import { Calendar } from "lucide-react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { event, week } from "./fixtures";

const create = vi.fn();
const weeks = vi.fn();
const upload = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: { create: (...a: unknown[]) => create(...a) },
  fashionWeeksRepo: { list: (...a: unknown[]) => weeks(...a) },
}));
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { uploadMedia: (...a: unknown[]) => upload(...a) },
}));
const account = vi.hoisted(() => ({
  current: { designer: { enabled: true } } as {
    designer: { enabled: boolean };
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: account.current }),
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { EventCreateScreen } from "./EventCreateScreen";

const renderScreen = () =>
  render(
    <ToastProvider>
      <EventCreateScreen />
    </ToastProvider>,
  );

beforeEach(() => {
  account.current = { designer: { enabled: true } };
  create.mockReset();
  push.mockReset();
  upload.mockReset();
  weeks.mockReset().mockResolvedValue({ items: [week()] });
});

describe("EventCreateScreen", () => {
  it("is for organisers and designers: another account gets one way forward", () => {
    account.current = { designer: { enabled: false } };
    renderScreen();
    expect(
      screen.getByText("Events are for organisers and designers"),
    ).toBeInTheDocument();
    expectGlyph(document.body, Calendar);
    expect(screen.getByRole("link", { name: "Browse Events" })).toHaveAttribute(
      "href",
      "/dashboard/events",
    );
    expect(screen.queryByRole("button", { name: "Publish Event" })).toBeNull();
  });

  it("starts tomorrow at 7:00 PM with the guest list on and no native picker anywhere", () => {
    const { container } = renderScreen();
    expect(
      screen.getByRole("button", { name: /^Time: 7:00 PM/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("button", { name: /^Location: Choose/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("switch", { name: "Show Guest List" }),
    ).toBeChecked();
    expect(
      container.querySelectorAll(
        "select, datalist, input[type=date], input[type=time], input[type=datetime-local]",
      ),
    ).toHaveLength(0);
  });

  it("names what to fix when the name is empty and nothing is sent", async () => {
    const user = userEvent.setup();
    renderScreen();
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    const summary = await screen.findByTestId("event-form-summary");
    expect(summary).toHaveTextContent("Fix 1 thing to publish");
    expect(summary).toHaveTextContent("Add an event name.");
    expect(
      screen.getByText("Add an event name", { selector: "p" }),
    ).toBeVisible();
    expect(create).not.toHaveBeenCalled();
  });

  it("publishes with the chosen fields in the event's zone and opens the event", async () => {
    const user = userEvent.setup();
    create.mockResolvedValue(event({ id: "evt-new" }));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: /^Location:/ }));
    const place = screen.getByRole("dialog", { name: "Location" });
    await user.type(within(place).getByLabelText("Venue"), "Landmark Centre");
    await user.type(within(place).getByLabelText("City"), "Lagos");
    // No country is assumed: Done waits until one is named.
    expect(within(place).getByLabelText("Country")).toHaveValue("");
    expect(within(place).getByRole("button", { name: "Done" })).toBeDisabled();
    await user.type(within(place).getByLabelText("Country"), "Nigeria");
    await user.click(within(place).getByRole("button", { name: "Done" }));
    await user.click(screen.getByRole("button", { name: /^Fashion Week/ }));
    await user.click(
      await screen.findByRole("radio", { name: /Africa Fashion Week Nigeria/ }),
    );
    await user.click(screen.getByRole("switch", { name: "Show Guest List" }));
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    await waitFor(() => expect(create).toHaveBeenCalledTimes(1));
    const body = create.mock.calls[0][0];
    expect(body).toMatchObject({
      kind: "fashion_week",
      title: "Studio Night",
      timezone: "Africa/Lagos",
      online: false,
      venue: { name: "Landmark Centre", city: "Lagos", country: "Nigeria" },
      fashion_week: "africa-fashion-week-nigeria",
      guest_list_visible: false,
    });
    expect(body.starts_at.endsWith("T18:00:00.000Z")).toBe(true);
    expect(Date.parse(body.ends_at) - Date.parse(body.starts_at)).toBe(
      3 * 3_600_000,
    );
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/events/evt-new"),
    );
  });

  it("an online event sends no venue", async () => {
    const user = userEvent.setup();
    create.mockResolvedValue(event({ id: "evt-new" }));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Live Q and A");
    await user.click(screen.getByRole("button", { name: /^Location:/ }));
    const place = screen.getByRole("dialog", { name: "Location" });
    await user.click(
      within(place).getByRole("switch", { name: "Online Event" }),
    );
    await user.click(within(place).getByRole("button", { name: "Done" }));
    expect(
      screen.getByRole("button", { name: /^Location: Online/ }),
    ).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    await waitFor(() => expect(create).toHaveBeenCalled());
    expect(create.mock.calls[0][0]).toMatchObject({
      online: true,
      venue: undefined,
    });
  });

  it("shows the saving state as skeleton fields with a disabled button", async () => {
    const user = userEvent.setup();
    create.mockReturnValue(new Promise(() => undefined));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    expect(await screen.findByTestId("event-form-skeleton")).toBeVisible();
    expect(
      screen.getByRole("button", { name: "Publish Event" }),
    ).toBeDisabled();
    expect(screen.getByTestId("event-create")).toHaveAttribute(
      "data-state",
      "saving",
    );
  });

  it("brings back the form with the API's words when the time is in the past", async () => {
    const user = userEvent.setup();
    create.mockRejectedValue(
      new ApiError("event_in_past", "x", 422, { field: "starts_at" }),
    );
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    expect(await screen.findByText("Pick a time in the future")).toBeVisible();
    expect(screen.getByTestId("event-form-summary")).toHaveTextContent(
      "Pick a date that is in the future.",
    );
    expect(screen.getByLabelText("Event Name")).toHaveValue("Studio Night");
  });

  it("says plainly when the call fails for another reason", async () => {
    const user = userEvent.setup();
    create.mockRejectedValue(new TypeError("Failed to fetch"));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    expect(
      await screen.findByText("Couldn't publish this event"),
    ).toBeVisible();
  });

  it("uploads a cover and sends its id", async () => {
    const user = userEvent.setup();
    URL.createObjectURL = vi.fn(() => "blob:cover");
    upload.mockResolvedValue({
      id: "media-1",
      url: "/api/mock/v1/media/media-1",
    });
    create.mockResolvedValue(event({ id: "evt-new" }));
    renderScreen();
    await user.upload(
      screen.getByTestId("event-cover-input"),
      new File(["x"], "cover.png", { type: "image/png" }),
    );
    expect(
      await screen.findByRole("button", { name: "Change Cover Photo" }),
    ).toBeVisible();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    await waitFor(() => expect(create).toHaveBeenCalled());
    expect(create.mock.calls[0][0].cover_media_id).toBe("media-1");
  });

  it("a cover that can't be uploaded says so and leaves the form usable", async () => {
    const user = userEvent.setup();
    URL.createObjectURL = vi.fn(() => "blob:cover");
    upload.mockRejectedValue(new Error("nope"));
    renderScreen();
    await user.upload(
      screen.getByTestId("event-cover-input"),
      new File(["x"], "cover.png", { type: "image/png" }),
    );
    expect(await screen.findByText("Couldn’t upload this photo")).toBeVisible();
    expect(
      screen.getByRole("button", { name: "Add Cover Photo" }),
    ).toBeVisible();
  });
});
