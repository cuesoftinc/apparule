// Your Looks in Wholesale Settings: a tap prices a look, Remove Price clears it.
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { WholesaleLooks } from "./WholesaleLooks";

const hooks = vi.hoisted(() => ({ useWholesaleLooks: vi.fn() }));
vi.mock("@/controllers/use-trade", () => hooks);

const look = (over = {}) => ({
  post_id: "look-1",
  caption: "Ankara Wrap Dress",
  image_url: null,
  price_minor: null,
  currency: "NGN",
  min_units: 1,
  visible: false,
  ...over,
});

const controller = (items: unknown[], over = {}) => ({
  state: { status: "ready", data: items },
  reload: vi.fn(),
  busy: false,
  failure: null,
  save: vi.fn().mockResolvedValue(true),
  remove: vi.fn().mockResolvedValue(true),
  ...over,
});

beforeEach(() => vi.clearAllMocks());

describe("WholesaleLooks", () => {
  it("lists the looks with their price and minimum", () => {
    hooks.useWholesaleLooks.mockReturnValue(
      controller([
        look(),
        look({
          post_id: "look-2",
          caption: "Aso Oke Set",
          price_minor: 4_800_000,
          min_units: 6,
        }),
      ]),
    );
    render(<WholesaleLooks />);
    expect(screen.getByText("Ankara Wrap Dress")).toBeInTheDocument();
    expect(screen.getByText("From 1 pieces")).toBeInTheDocument();
    expect(screen.getByText(/From 6 pieces/)).toBeInTheDocument();
  });

  it("a tap prices the look", async () => {
    const c = controller([look()]);
    hooks.useWholesaleLooks.mockReturnValue(c);
    render(<WholesaleLooks />);
    await userEvent.click(screen.getByText("Ankara Wrap Dress"));
    await userEvent.type(screen.getByLabelText("Price per Piece"), "480");
    await userEvent.clear(screen.getByLabelText("Minimum Pieces"));
    await userEvent.type(screen.getByLabelText("Minimum Pieces"), "6");
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    await waitFor(() =>
      expect(c.save).toHaveBeenCalledWith("look-1", {
        price_minor: 48_000,
        currency: "NGN",
        min_units: 6,
      }),
    );
  });

  it("refuses a missing price", async () => {
    const c = controller([look()]);
    hooks.useWholesaleLooks.mockReturnValue(c);
    render(<WholesaleLooks />);
    await userEvent.click(screen.getByText("Ankara Wrap Dress"));
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    expect(c.save).not.toHaveBeenCalled();
    expect(
      screen.getByText(/Enter a price, a three-letter currency code/),
    ).toBeInTheDocument();
  });

  it("Remove Price takes a priced look out", async () => {
    const c = controller([look({ price_minor: 4_800_000, visible: true })]);
    hooks.useWholesaleLooks.mockReturnValue(c);
    render(<WholesaleLooks />);
    await userEvent.click(screen.getByText("Ankara Wrap Dress"));
    await userEvent.click(screen.getByRole("button", { name: "Remove Price" }));
    expect(c.remove).toHaveBeenCalledWith("look-1");
  });
});
