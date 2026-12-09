import { expectGlyph } from "@/components/ui/test-glyph";
import { Radio } from "lucide-react";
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
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: {
    create: (...a: unknown[]) => create(...a),
    ingest: (...a: unknown[]) => ingest(...a),
    start: (...a: unknown[]) => start(...a),
  },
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

beforeEach(() => {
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

  it("shows the starting state as skeleton fields with a disabled button", async () => {
    const user = userEvent.setup();
    create.mockReturnValue(new Promise(() => undefined));
    render(<GoLiveScreen />);
    await user.type(screen.getByLabelText("Title"), "Fittings");
    await user.click(screen.getByRole("button", { name: "Go Live" }));
    expect(await screen.findByTestId("go-live-skeleton")).toBeVisible();
    expect(screen.getByRole("button", { name: "Go Live" })).toBeDisabled();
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
});
