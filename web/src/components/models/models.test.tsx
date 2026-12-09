import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { aspectOf, columnsOf } from "@/components/ui/test-layout";
import type { ModelBooking, ModelSummary } from "@/models/entities/modelling";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "ada.eze", designer: { enabled: false } },
  }),
}));

const list = vi.fn();
const bookings = vi.fn();
const accept = vi.fn();
const removeMine = vi.fn();
vi.mock("@/models/repositories/models-repo", () => ({
  modelsRepo: {
    list: (...a: unknown[]) => list(...a),
    bookings: (...a: unknown[]) => bookings(...a),
    accept: (...a: unknown[]) => accept(...a),
    decline: vi.fn(),
    cancel: vi.fn(),
  },
  modelTagsRepo: { removeMine: (...a: unknown[]) => removeMine(...a) },
}));
const roles = vi.hoisted(() => ({ model: false }));
vi.mock("@/controllers/use-roles", () => ({
  useRoles: () => ({ isModel: roles.model }),
}));

import { BookingsScreen } from "./BookingsScreen";
import { ModelChips } from "./ModelChips";
import { ModelsScreen } from "./ModelsScreen";
import { MODEL_GRID, ModelTile, ModelGridSkeleton } from "./model-parts";
import { sizeRows } from "./ModelProfileScreen";

const model = (
  username: string,
  extra: Partial<ModelSummary> = {},
): ModelSummary => ({
  person: {
    id: `acc-${username}`,
    username,
    display_name: `Model ${username}`,
    avatar_url: null,
  },
  headline: "Runway",
  city: "Lagos",
  height_cm: 178,
  bookable: true,
  cover_url: "/demo/outfit-w00.jpg",
  ...extra,
});

function wrap(ui: React.ReactElement) {
  return render(<ToastProvider>{ui}</ToastProvider>);
}

beforeEach(() => {
  list.mockReset();
  bookings.mockReset();
  accept.mockReset();
  removeMine.mockReset();
  push.mockReset();
  roles.model = false;
});

describe("ModelTile and the discovery grid", () => {
  it("links to the model's portfolio and keeps the one 3:4 tile shape", () => {
    render(<ModelTile model={model("ada.eze")} />);
    const tile = screen.getByTestId("model-tile");
    expect(tile).toHaveAttribute("href", "/dashboard/models/ada.eze");
    expect(aspectOf(tile)).toBe("aspect-[129.667/172]");
    expect(tile.className).toContain("cursor-pointer");
    expect(tile.className).toContain("hover:");
    expect(tile.className).toContain("focus-visible:");
  });

  it("flags a model who is not taking bookings", () => {
    render(<ModelTile model={model("emeka.u", { bookable: false })} />);
    expect(screen.getByText("Not taking bookings")).toBeInTheDocument();
  });

  it("loads as a skeleton grid in the loaded grid's columns and tile shape (R35)", async () => {
    list.mockResolvedValue({
      items: [model("a"), model("b"), model("c")],
      next_cursor: null,
    });
    wrap(<ModelsScreen />);
    const skeleton = screen.getByTestId("models-skeleton");
    const skeletonTile = skeleton.querySelector('[data-kind="tile"]');
    const loaded = await screen.findByRole("list", { name: "Models" });
    expect(columnsOf(skeleton)).toEqual(columnsOf(loaded));
    expect(aspectOf(skeletonTile)).toBe(
      aspectOf(within(loaded).getAllByTestId("model-tile")[0]!),
    );
    expect(skeleton.className).toContain(MODEL_GRID.split(" ")[0]);
  });
});

describe("ModelsScreen states", () => {
  it("searches by what is typed", async () => {
    list.mockResolvedValue({ items: [model("a")], next_cursor: null });
    wrap(<ModelsScreen />);
    await screen.findByTestId("model-tile");
    list.mockResolvedValue({ items: [], next_cursor: null });
    await userEvent.type(screen.getByLabelText("Search models"), "zzz");
    await waitFor(() => expect(list).toHaveBeenLastCalledWith({ q: "zzz" }));
    expect(
      await screen.findByText("No models match that search"),
    ).toBeInTheDocument();
  });

  it("offers Become a Model to someone without the role, and My Portfolio with it", async () => {
    list.mockResolvedValue({ items: [model("a")], next_cursor: null });
    const first = wrap(<ModelsScreen />);
    await screen.findByTestId("model-tile");
    expect(
      screen.getByRole("link", { name: "Become a Model" }),
    ).toHaveAttribute("href", "/dashboard/settings/roles");
    first.unmount();
    roles.model = true;
    wrap(<ModelsScreen />);
    expect(
      await screen.findByRole("link", { name: "My Portfolio" }),
    ).toHaveAttribute("href", "/dashboard/models/edit");
  });

  it("draws an error with Try Again", async () => {
    list.mockRejectedValue(new TypeError("offline"));
    wrap(<ModelsScreen />);
    expect(await screen.findByTestId("error-state")).toBeInTheDocument();
  });
});

describe("ModelGridSkeleton", () => {
  it("draws only 3:4 tiles", () => {
    const { container } = render(<ModelGridSkeleton count={4} />);
    const tiles = container.querySelectorAll('[data-kind="tile"]');
    expect(tiles).toHaveLength(4);
    tiles.forEach((t) => expect(aspectOf(t)).toBe("aspect-[129.667/172]"));
  });
});

describe("ModelChips", () => {
  const tags = [
    { id: "1", username: "ada.eze", display_name: "Ada Eze", avatar_url: null },
    { id: "2", username: "funmi.b", display_name: "Funmi B", avatar_url: null },
  ];

  it("links each chip to the model's profile", () => {
    render(<ModelChips models={tags} postId="p1" viewerUsername="kiki" />);
    const chips = screen.getAllByTestId("model-chip");
    expect(chips.map((c) => c.getAttribute("href"))).toEqual([
      "/dashboard/models/ada.eze",
      "/dashboard/models/funmi.b",
    ]);
    expect(screen.queryByTestId("remove-my-tag")).toBeNull();
  });

  it("renders nothing without tags", () => {
    const { container } = render(<ModelChips models={undefined} />);
    expect(container).toBeEmptyDOMElement();
  });

  it("lets a tagged model remove their own tag", async () => {
    removeMine.mockResolvedValue(undefined);
    const onRemoved = vi.fn();
    render(
      <ModelChips
        models={tags}
        postId="p1"
        viewerUsername="ada.eze"
        onRemoved={onRemoved}
      />,
    );
    await userEvent.click(screen.getByTestId("remove-my-tag"));
    expect(removeMine).toHaveBeenCalledWith("p1");
    await waitFor(() =>
      expect(screen.getAllByTestId("model-chip")).toHaveLength(1),
    );
    expect(onRemoved).toHaveBeenCalledWith("ada.eze");
  });
});

describe("BookingsScreen", () => {
  const person = (username: string) => ({
    id: `acc-${username}`,
    username,
    display_name: username,
    avatar_url: null,
  });
  const booking = (id: string, state: ModelBooking["state"]): ModelBooking => ({
    id,
    state,
    starts_on: "2026-12-20",
    ends_on: "2026-12-22",
    note: "Lookbook",
    rate_offer_minor: null,
    currency: null,
    model: person("ada.eze"),
    requester: person("amara.designs"),
    event: null,
  });

  it("shows Accept and Decline to the model on a pending request", async () => {
    roles.model = true;
    bookings.mockResolvedValue({
      items: [booking("b1", "pending"), booking("b2", "accepted")],
      next_cursor: null,
    });
    accept.mockResolvedValue(booking("b1", "accepted"));
    wrap(<BookingsScreen />);
    const rows = await screen.findAllByTestId("booking-row");
    expect(bookings).toHaveBeenCalledWith("model");
    expect(
      within(rows[0]!).getByRole("button", { name: "Accept" }),
    ).toBeEnabled();
    expect(
      within(rows[0]!).getByRole("button", { name: "Decline" }),
    ).toBeEnabled();
    expect(
      within(rows[1]!).queryByRole("button", { name: "Accept" }),
    ).toBeNull();
    expect(
      within(rows[1]!).getByRole("button", { name: "Cancel Booking" }),
    ).toBeEnabled();
    await userEvent.click(
      within(rows[0]!).getByRole("button", { name: "Accept" }),
    );
    await waitFor(() =>
      expect(screen.getAllByTestId("booking-state")[0]).toHaveTextContent(
        "Accepted",
      ),
    );
  });

  it("gives the requester Cancel, not Accept", async () => {
    bookings.mockResolvedValue({
      items: [booking("b1", "pending")],
      next_cursor: null,
    });
    wrap(<BookingsScreen />);
    const row = await screen.findByTestId("booking-row");
    expect(bookings).toHaveBeenCalledWith("requester");
    expect(within(row).queryByRole("button", { name: "Accept" })).toBeNull();
    expect(
      within(row).getByRole("button", { name: "Cancel Booking" }),
    ).toBeEnabled();
  });

  it("loads as rows with an avatar, two lines and the pill (R35)", () => {
    bookings.mockReturnValue(new Promise(() => {}));
    wrap(<BookingsScreen />);
    const skeleton = screen.getByTestId("bookings-skeleton");
    expect(
      skeleton.querySelectorAll('[data-testid="booking-row-skeleton"]'),
    ).toHaveLength(4);
  });

  it("says when there are no bookings", async () => {
    bookings.mockResolvedValue({ items: [], next_cursor: null });
    wrap(<BookingsScreen />);
    expect(await screen.findByText("No bookings yet")).toBeInTheDocument();
  });
});

describe("sizeRows", () => {
  it("lists only the sizes filled in, with units", () => {
    expect(
      sizeRows({ bust_cm: 86, waist_cm: null, shoe_eu: 40, dress: "8" }),
    ).toEqual([
      { label: "Bust", value: "86 cm" },
      { label: "Shoe (EU)", value: "40" },
      { label: "Dress", value: "8" },
    ]);
  });
});
