import { expectGlyph } from "@/components/ui/test-glyph";
import { Radio } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import type { Post } from "@/models/entities/post";
import { stream } from "./fixtures";

const create = vi.fn();
const ingest = vi.fn();
const start = vi.fn();
const posts = vi.fn();
const end = vi.fn();
const myEvents = vi.fn();
const eventGet = vi.fn();
const settings = vi.fn();
const tiers = vi.fn();
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: {
    create: (...a: unknown[]) => create(...a),
    ingest: (...a: unknown[]) => ingest(...a),
    start: (...a: unknown[]) => start(...a),
    end: (...a: unknown[]) => end(...a),
  },
  eventsRepo: {
    list: (...a: unknown[]) => myEvents(...a),
    get: (...a: unknown[]) => eventGet(...a),
  },
}));
vi.mock("@/models/repositories/live-scale-repo", () => ({
  liveScaleRepo: { settings: (...a: unknown[]) => settings(...a) },
}));
vi.mock("@/models/repositories/ticketing-repo", () => ({
  ticketsRepo: { tiers: (...a: unknown[]) => tiers(...a) },
}));
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: { posts: (...a: unknown[]) => posts(...a) },
}));
const account = vi.hoisted(() => ({
  current: {
    username: "amara.designs",
    designer: { enabled: true },
    age_band: "18_plus",
  } as Record<string, unknown>,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account: account.current }),
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { GoLiveScreen } from "./GoLiveScreen";

const look = (id: string, caption: string, price: number | null): Post =>
  ({
    id,
    caption,
    base_price_cents: price,
    currency: "GBP",
    media: [{ url: "/demo/outfit-w01.jpg" }],
  }) as unknown as Post;

const event = (id: string, title: string, status = "published") => ({
  id,
  title,
  status,
});
const tier = (id: string, price: number) => ({
  id,
  event_id: "e1",
  name: id === "t1" ? "General" : "Front Row",
  price_minor: price,
  currency: "NGN",
  quantity: 100,
  sold: 10,
  remaining: 90,
});

beforeEach(() => {
  end.mockReset().mockResolvedValue(undefined);
  settings.mockReset().mockResolvedValue({});
  myEvents.mockReset().mockResolvedValue({
    items: [event("e1", "Opening Night"), event("e2", "Draft Show", "draft")],
    next_cursor: null,
  });
  tiers
    .mockReset()
    .mockResolvedValue({ items: [tier("t1", 500000), tier("t2", 2500000)] });
  account.current = {
    username: "amara.designs",
    designer: { enabled: true },
    age_band: "18_plus",
  };
  create.mockReset().mockResolvedValue(stream({ id: "live-new" }));
  ingest.mockReset().mockResolvedValue({ url: "rtmps://x", stream_key: "k" });
  start.mockReset().mockResolvedValue(stream({ id: "live-new" }));
  posts.mockReset().mockResolvedValue({
    items: [look("p1", "Ankara Suit", 8500), look("p2", "Kaftan", null)],
    next_cursor: null,
  });
  push.mockReset();
});

describe("GoLiveScreen", () => {
  it("is for designers aged 18 and over", () => {
    account.current = { username: "kiki", designer: { enabled: false } };
    render(<GoLiveScreen />);
    expect(
      screen.getByText("Live is for designers and organisers"),
    ).toBeVisible();
    expectGlyph(document.body, Radio);
    expect(
      screen.getByRole("link", { name: "Browse Runways" }),
    ).toHaveAttribute("href", "/dashboard/live");
    expect(screen.queryByRole("button", { name: "Go Live" })).toBeNull();
  });

  it("a minor designer is held back too", () => {
    account.current = {
      username: "tola",
      designer: { enabled: true },
      age_band: "13_17",
    };
    render(<GoLiveScreen />);
    expect(
      screen.getByText("Live is for accounts aged 18 and over"),
    ).toBeVisible();
    expect(screen.queryByRole("button", { name: "Go Live" })).toBeNull();
  });

  it("an organiser aged 18 and over can go live without a designer account", () => {
    account.current = {
      username: "org",
      designer: { enabled: false },
      roles: ["organiser"],
      age_band: "18_plus",
    };
    render(<GoLiveScreen />);
    expect(screen.getByRole("button", { name: "Go Live" })).toBeVisible();
  });

  it("an organiser under 18 is held back with a quiet explanation", () => {
    account.current = {
      username: "org",
      designer: { enabled: false },
      roles: ["organiser"],
      age_band: "13_17",
    };
    render(<GoLiveScreen />);
    expect(
      screen.getByText("Live is for accounts aged 18 and over"),
    ).toBeVisible();
    expect(screen.queryByRole("button", { name: "Go Live" })).toBeNull();
  });

  it("draws the preview with Flip camera, the fields and the stream limits", () => {
    render(<GoLiveScreen />);
    expect(screen.getByTestId("live-preview")).toBeVisible();
    expect(screen.getByRole("button", { name: "Flip camera" })).toBeVisible();
    expect(screen.getByLabelText("Title")).toHaveValue("");
    expect(
      screen.getByRole("button", { name: /^Pinned Look: None/ }),
    ).toBeVisible();
    expect(
      screen.getByRole("switch", { name: "Allow Comments" }),
    ).toBeChecked();
    expect(
      screen.getByText(
        "Streams last up to 4 hours and end after 5 minutes with no signal.",
      ),
    ).toBeVisible();
  });

  it("asks for a title and starts nothing without one", async () => {
    const user = userEvent.setup();
    render(<GoLiveScreen />);
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    expect(await screen.findByText("Add a title")).toBeVisible();
    expect(create).not.toHaveBeenCalled();
  });

  it("opens the stream, asks for the encoder, starts it and opens the broadcast", async () => {
    const user = userEvent.setup();
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Ankara Fittings Live");
    await user.click(screen.getByRole("button", { name: /^Pinned Look:/ }));
    await user.click(
      await screen.findByRole("radio", { name: /Ankara Suit · £85/ }),
    );
    expect(
      screen.getByRole("button", { name: /^Pinned Look: Ankara Suit · £85/ }),
    ).toBeVisible();
    await user.click(screen.getByRole("switch", { name: "Allow Comments" }));
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/live/go/live-new"),
    );
    expect(create).toHaveBeenCalledWith({
      title: "Ankara Fittings Live",
      event_id: null,
      look_post_id: "p1",
      allow_comments: false,
    });
    expect(ingest).toHaveBeenCalledWith("live-new");
    expect(start).toHaveBeenCalledWith("live-new");
    expect(
      create.mock.invocationCallOrder[0] < ingest.mock.invocationCallOrder[0] &&
        ingest.mock.invocationCallOrder[0] < start.mock.invocationCallOrder[0],
    ).toBe(true);
  });

  it("lists the looks with a None row and a price only where there is one", async () => {
    const user = userEvent.setup();
    render(<GoLiveScreen />);
    await user.click(screen.getByRole("button", { name: /^Pinned Look:/ }));
    const group = await screen.findByRole("radiogroup", {
      name: "Pinned look",
    });
    expect(within(group).getAllByRole("radio")).toHaveLength(3);
    expect(within(group).getByRole("radio", { name: "Kaftan" })).toBeVisible();
    expect(within(group).getByRole("radio", { name: "None" })).toHaveAttribute(
      "aria-checked",
      "true",
    );
  });

  it("says when you already have a live stream", async () => {
    const user = userEvent.setup();
    create.mockRejectedValue(new ApiError("live_already_active", "x", 409));
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    expect(await screen.findByTestId("go-live-problem")).toHaveTextContent(
      "You already have a live stream",
    );
    expect(screen.getByLabelText("Title")).toHaveValue("Fittings");
    expect(push).not.toHaveBeenCalled();
  });

  it("says when the stream could not start", async () => {
    const user = userEvent.setup();
    start.mockRejectedValue(new TypeError("Failed to fetch"));
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    expect(await screen.findByTestId("go-live-problem")).toHaveTextContent(
      "Couldn't start the stream",
    );
    // The stream that never started is closed, so the host is not locked out.
    expect(end).toHaveBeenCalledWith("live-new");
  });

  it("a host with no looks sees no Pinned Look or Running Order", async () => {
    posts.mockResolvedValue({ items: [], next_cursor: null });
    render(<GoLiveScreen />);
    expect(await screen.findByLabelText("Title")).toBeVisible();
    expect(screen.queryByText("Pinned Look")).toBeNull();
    expect(screen.queryByText("Running Order")).toBeNull();
  });

  it("waits for the channel to open when the encoder address is not ready (202)", async () => {
    const user = userEvent.setup();
    ingest
      .mockReset()
      .mockResolvedValueOnce(undefined)
      .mockResolvedValue({ url: "rtmps://x", stream_key: "k" });
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    await waitFor(() => expect(push).toHaveBeenCalled(), { timeout: 4000 });
    expect(ingest).toHaveBeenCalledTimes(2);
    expect(end).not.toHaveBeenCalled();
  });

  it("waits for the encoder to connect before it starts", async () => {
    const user = userEvent.setup();
    start
      .mockReset()
      .mockRejectedValueOnce(
        new ApiError("stream_not_ready", "Connect your encoder first", 409),
      )
      .mockResolvedValue(stream({ id: "live-new" }));
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    await waitFor(() => expect(push).toHaveBeenCalled(), { timeout: 4000 });
    expect(start).toHaveBeenCalledTimes(2);
    expect(end).not.toHaveBeenCalled();
  });

  it("a host locked out by an open stream can end it from the page", async () => {
    const user = userEvent.setup();
    create.mockRejectedValueOnce(
      new ApiError("live_already_active", "x", 409, { stream_id: "old-1" }),
    );
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    await user.click(
      await screen.findByRole("button", { name: "End Live Stream" }),
    );
    expect(end).toHaveBeenCalledWith("old-1");
    await waitFor(() =>
      expect(screen.queryByTestId("go-live-problem")).toBeNull(),
    );
  });

  it("a refusal for age or role is told in the page, not as a failure", async () => {
    const user = userEvent.setup();
    create.mockRejectedValue(new ApiError("forbidden", "x", 403));
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    expect(await screen.findByTestId("go-live-problem")).toHaveTextContent(
      "Live is for designers and organisers aged 18 and over",
    );
  });

  describe("a running order from the line-up", () => {
    it("an organiser with no looks of their own orders the line-up's looks once an event is chosen", async () => {
      const user = userEvent.setup();
      posts.mockImplementation((username: string) =>
        Promise.resolve({
          items:
            username === "tunde.o" ? [look("lp1", "Aso Oke Gown", 12000)] : [],
          next_cursor: null,
        }),
      );
      eventGet.mockResolvedValue({
        id: "e1",
        lineup: [{ username: "tunde.o", display_name: "Tunde" }],
      });
      render(<GoLiveScreen />);
      expect(await screen.findByLabelText("Title")).toBeVisible();
      await waitFor(() =>
        expect(screen.queryByText("Running Order")).toBeNull(),
      );
      await user.click(screen.getByRole("button", { name: /^Who Can Watch:/ }));
      const group = await screen.findByRole("radiogroup", {
        name: "Who can watch",
      });
      await user.click(
        await within(group).findByRole("radio", { name: "Opening Night" }),
      );
      await user.click(await screen.findByRole("button", { name: "Done" }));
      await user.click(
        await screen.findByRole("button", { name: /^Running Order/ }),
      );
      expect(await screen.findByText("Aso Oke Gown")).toBeVisible();
    });
  });

  describe("who can watch", () => {
    const openAccess = async (user: ReturnType<typeof userEvent.setup>) => {
      await user.click(screen.getByRole("button", { name: /^Who Can Watch:/ }));
      return screen.findByRole("radiogroup", { name: "Who can watch" });
    };

    it("starts free and lists only published events with their tiers", async () => {
      const user = userEvent.setup();
      render(<GoLiveScreen />);
      expect(
        screen.getByRole("button", { name: "Who Can Watch: Free" }),
      ).toBeVisible();
      const group = await openAccess(user);
      expect(
        await within(group).findByRole("radio", { name: "Opening Night" }),
      ).toBeVisible();
      expect(
        within(group).queryByRole("radio", { name: "Draft Show" }),
      ).toBeNull();
      await user.click(
        within(group).getByRole("radio", { name: "Opening Night" }),
      );
      const list = await screen.findByTestId("access-tiers");
      expect(list).toHaveTextContent("General");
      expect(list).toHaveTextContent("Front Row");
      expect(screen.getByRole("button", { name: "Done" })).toBeEnabled();
      expect(
        within(list).getByRole("link", { name: "Edit Ticket Tiers" }),
      ).toHaveAttribute("href", "/dashboard/events/e1/tickets");
    });

    it("goes live ticketed through the event, ticketing before the encoder", async () => {
      const user = userEvent.setup();
      render(<GoLiveScreen />);
      await user.type(screen.getByLabelText("Title"), "Opening Night Live");
      const group = await openAccess(user);
      await user.click(
        await within(group).findByRole("radio", { name: "Opening Night" }),
      );
      await user.click(await screen.findByRole("button", { name: "Done" }));
      expect(
        screen.getByRole("button", {
          name: "Who Can Watch: Ticketed · Opening Night",
        }),
      ).toBeVisible();
      await user.click(screen.getByRole("button", { name: "Go Live" }));
      await waitFor(() =>
        expect(push).toHaveBeenCalledWith("/dashboard/live/go/live-new"),
      );
      expect(create).toHaveBeenCalledWith(
        expect.objectContaining({ event_id: "e1" }),
      );
      expect(settings).toHaveBeenCalledWith("live-new", { access: "ticketed" });
      expect(settings.mock.invocationCallOrder[0]).toBeLessThan(
        ingest.mock.invocationCallOrder[0],
      );
    });

    it("offers to add tiers when the event sells none", async () => {
      tiers.mockResolvedValue({ items: [] });
      const user = userEvent.setup();
      render(<GoLiveScreen />);
      const group = await openAccess(user);
      await user.click(
        await within(group).findByRole("radio", { name: "Opening Night" }),
      );
      expect(
        await screen.findByRole("link", { name: "Add Ticket Tiers" }),
      ).toBeVisible();
      expect(screen.getByText("Add ticket tiers first")).toBeVisible();
      expect(screen.getByRole("button", { name: "Done" })).toBeDisabled();
    });

    it("says so when there is no published event", async () => {
      myEvents.mockResolvedValue({
        items: [event("e2", "Draft Show", "draft")],
        next_cursor: null,
      });
      const user = userEvent.setup();
      render(<GoLiveScreen />);
      await openAccess(user);
      expect(await screen.findByTestId("access-no-events")).toBeVisible();
    });

    it("closes the stream it opened when it can't be ticketed", async () => {
      settings.mockRejectedValue(new ApiError("no_ticket_tiers", "x", 409));
      const user = userEvent.setup();
      render(<GoLiveScreen />);
      await user.type(screen.getByLabelText("Title"), "Opening Night Live");
      const group = await openAccess(user);
      await user.click(
        await within(group).findByRole("radio", { name: "Opening Night" }),
      );
      await user.click(await screen.findByRole("button", { name: "Done" }));
      await user.click(screen.getByRole("button", { name: "Go Live" }));
      expect(await screen.findByText("Add a ticket tier first")).toBeVisible();
      expect(end).toHaveBeenCalledWith("live-new");
      expect(ingest).not.toHaveBeenCalled();
      expect(push).not.toHaveBeenCalled();
    });
  });
});
