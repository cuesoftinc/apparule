import { expectGlyph } from "@/components/ui/test-glyph";
import { Calendar } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { resetCountriesForTest } from "@/controllers/use-countries";
import { event, week } from "./fixtures";

const create = vi.fn();
const update = vi.fn();
const get = vi.fn();
const weeks = vi.fn();
const upload = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  eventsRepo: {
    create: (...a: unknown[]) => create(...a),
    update: (...a: unknown[]) => update(...a),
    get: (...a: unknown[]) => get(...a),
  },
  fashionWeeksRepo: { list: (...a: unknown[]) => weeks(...a) },
}));
vi.mock("@/models/repositories/reference-repo", () => ({
  referenceRepo: {
    countries: () =>
      Promise.resolve([
        { code: "GH", name: "Ghana", currency: "GHS" },
        { code: "NG", name: "Nigeria", currency: "NGN" },
      ]),
  },
}));
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { uploadMedia: (...a: unknown[]) => upload(...a) },
}));
const account = vi.hoisted(() => ({
  current: { designer: { enabled: true } } as Record<string, unknown>,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: account.current }),
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { EventCreateScreen } from "./EventCreateScreen";

const renderScreen = (props: { editId?: string } = {}) =>
  render(
    <ToastProvider>
      <EventCreateScreen {...props} />
    </ToastProvider>,
  );

beforeEach(() => {
  resetCountriesForTest();
  account.current = { designer: { enabled: true } };
  create.mockReset();
  update.mockReset();
  get.mockReset();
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

  it("starts tomorrow at 7:00 PM with the guest list off and no native picker anywhere", () => {
    const { container } = renderScreen();
    expect(
      screen.getByRole("button", { name: /^Time: 7:00 PM/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("button", { name: /^Location: Choose/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("switch", { name: "Show Guest List" }),
    ).not.toBeChecked();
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
    expect(within(place).queryByLabelText("Country")).toBeNull();
    await user.click(within(place).getByRole("button", { name: "Done" }));
    // The country is the form's own searchable field, here picked by name.
    await user.click(screen.getByRole("combobox", { name: "Country" }));
    await user.keyboard("nige");
    await user.click(await screen.findByRole("option", { name: "Nigeria" }));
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
      venue: { name: "Landmark Centre", city: "Lagos", country: "NG" },
      fashion_week: "africa-fashion-week-nigeria",
      guest_list_visible: true,
    });
    expect(body.starts_at.endsWith("T18:00:00.000Z")).toBe(true);
    expect(Date.parse(body.ends_at) - Date.parse(body.starts_at)).toBe(
      3 * 3_600_000,
    );
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/events/evt-new"),
    );
  });

  describe("the Country field", () => {
    const language = (value: string) =>
      vi.spyOn(window.navigator, "language", "get").mockReturnValue(value);

    it("defaults to the host's account country before the device region", async () => {
      language("en-NG");
      account.current = {
        designer: { enabled: true },
        profile_location: { city: "Accra", state: "", country: "GH" },
      };
      renderScreen();
      expect(
        await screen.findByRole("combobox", { name: "Country" }),
      ).toHaveTextContent("Ghana");
    });

    it("then to the device region", async () => {
      language("en-NG");
      renderScreen();
      expect(
        await screen.findByRole("combobox", { name: "Country" }),
      ).toHaveTextContent("Nigeria");
    });

    it("is empty without either, and publishing waits until one is picked", async () => {
      const user = userEvent.setup();
      language("en");
      create.mockResolvedValue(event({ id: "evt-new" }));
      renderScreen();
      await user.type(screen.getByLabelText("Event Name"), "Studio Night");
      expect(
        screen.getByRole("combobox", { name: "Country" }),
      ).toHaveTextContent("Select a country");
      await user.click(screen.getByRole("button", { name: "Publish Event" }));
      expect(await screen.findByTestId("event-form-summary")).toHaveTextContent(
        "Choose a country",
      );
      expect(create).not.toHaveBeenCalled();
      await user.click(screen.getByRole("combobox", { name: "Country" }));
      await user.click(await screen.findByRole("option", { name: "Ghana" }));
      await user.click(screen.getByRole("button", { name: "Publish Event" }));
      await waitFor(() => expect(create).toHaveBeenCalledTimes(1));
      expect(create.mock.calls[0][0].venue.country).toBe("GH");
    });

    it("is not asked of an online event", async () => {
      const user = userEvent.setup();
      language("en");
      renderScreen();
      await user.click(screen.getByRole("button", { name: /^Location:/ }));
      const place = screen.getByRole("dialog", { name: "Location" });
      await user.click(
        within(place).getByRole("switch", { name: "Online Event" }),
      );
      await user.click(within(place).getByRole("button", { name: "Done" }));
      expect(screen.queryByRole("combobox", { name: "Country" })).toBeNull();
    });

    it("opens an edited event on its own country", async () => {
      language("en-NG");
      get.mockResolvedValue(
        event({
          id: "evt-9",
          is_host: true,
          starts_at: "2099-12-05T18:00:00.000Z",
          venue: { name: "Hall", city: "Accra", country: "Ghana" },
          guest_list_visible: true,
        }),
      );
      renderScreen({ editId: "evt-9" });
      expect(
        await screen.findByRole("combobox", { name: "Country" }),
      ).toHaveTextContent("Ghana");
      expect(
        screen.getByRole("switch", { name: "Show Guest List" }),
      ).toBeChecked();
    });
  });

  it("sends the description and the end time the host chose", async () => {
    const user = userEvent.setup();
    create.mockResolvedValue(event({ id: "evt-new" }));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.type(
      screen.getByLabelText("Description (Optional)"),
      "Ankara and aso oke",
    );
    expect(
      screen.getByRole("button", { name: /^Ends: 10:00 PM/ }),
    ).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    await waitFor(() => expect(create).toHaveBeenCalledTimes(1));
    expect(create.mock.calls[0][0]).toMatchObject({
      description: "Ankara and aso oke",
    });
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
    expect(upload.mock.calls[0][1]).toMatchObject({ kind: "event_cover" });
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

  it("an organiser aged 18 and over can host without a designer account", () => {
    account.current = {
      designer: { enabled: false },
      roles: ["organiser"],
      age_band: "18_plus",
    };
    renderScreen();
    expect(screen.getByRole("button", { name: "Publish Event" })).toBeVisible();
  });

  it("an account under 18 is told hosting is for 18 and over, quietly", () => {
    account.current = {
      designer: { enabled: true },
      roles: ["organiser"],
      age_band: "13_17",
    };
    renderScreen();
    expect(
      screen.getByText("Hosting is for accounts aged 18 and over"),
    ).toBeVisible();
    expect(screen.queryByRole("button", { name: "Publish Event" })).toBeNull();
  });

  it("Save Draft keeps the event a draft and goes to My Events", async () => {
    const user = userEvent.setup();
    create.mockResolvedValue(event({ id: "evt-d", status: "draft" }));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: "Save Draft" }));
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/events/mine"),
    );
    expect(update).not.toHaveBeenCalled();
  });

  it("Publish Event publishes a draft the API created", async () => {
    const user = userEvent.setup();
    create.mockResolvedValue(event({ id: "evt-d", status: "draft" }));
    update.mockResolvedValue(event({ id: "evt-d" }));
    renderScreen();
    await user.type(screen.getByLabelText("Event Name"), "Studio Night");
    await user.click(screen.getByRole("button", { name: "Publish Event" }));
    await waitFor(() =>
      expect(update).toHaveBeenCalledWith("evt-d", { status: "published" }),
    );
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/events/evt-d"),
    );
  });

  it("edits an event: the form opens filled and Save Event sends only an update", async () => {
    const user = userEvent.setup();
    get.mockResolvedValue(
      event({
        id: "evt-9",
        title: "Old Name",
        is_host: true,
        starts_at: "2099-12-05T18:00:00.000Z",
        online: true,
        venue: undefined,
        guest_list_visible: false,
        description: "Ankara night",
      }),
    );
    update.mockResolvedValue(event({ id: "evt-9", title: "New Name" }));
    renderScreen({ editId: "evt-9" });
    expect(await screen.findByDisplayValue("Old Name")).toBeVisible();
    expect(
      screen.getByRole("button", { name: /^Time: 7:00 PM/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("button", { name: /^Location: Online/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("switch", { name: "Show Guest List" }),
    ).not.toBeChecked();
    const name = screen.getByLabelText("Event Name");
    await user.clear(name);
    await user.type(name, "New Name");
    await user.click(screen.getByRole("button", { name: "Save Event" }));
    await waitFor(() => expect(update).toHaveBeenCalled());
    expect(update.mock.calls[0][0]).toBe("evt-9");
    expect(update.mock.calls[0][1]).toMatchObject({
      title: "New Name",
      online: true,
      description: "Ankara night",
      ends_at: "2099-12-05T21:00:00.000Z",
    });
    expect(create).not.toHaveBeenCalled();
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/events/evt-9"),
    );
  });

  it("someone else's event cannot be edited", async () => {
    get.mockResolvedValue(event({ id: "evt-9", is_host: false }));
    renderScreen({ editId: "evt-9" });
    expect(await screen.findByText("This isn't your event")).toBeVisible();
  });
});
