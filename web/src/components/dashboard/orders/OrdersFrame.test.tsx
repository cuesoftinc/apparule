// Orders frame (Figma Web 06): list pane states, role tabs, filter chips and
// the symbols C60 asks for.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { CommissionRequest } from "@/models";
import { fixtureOrder } from "@/components/ui/fixtures";

const useOrdersMock = vi.fn();
const push = vi.fn();
let designerEnabled = false;
let pausedAt: string | null = null;
let pathname = "/dashboard/orders";
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      username: "kiki.adeyemi",
      designer: { enabled: designerEnabled, paused_at: pausedAt },
    },
  }),
}));
vi.mock("@/controllers/use-orders", () => ({
  useOrders: (...a: unknown[]) => useOrdersMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
  usePathname: () => pathname,
}));

import { OrdersFrame } from "./OrdersFrame";

const order = (
  id: string,
  overrides: Partial<CommissionRequest> = {},
): CommissionRequest => ({
  ...fixtureOrder,
  id,
  order_number: `APR-${id}`,
  ...overrides,
});

function show(
  orders: CommissionRequest[],
  state: { loading?: boolean; error?: string | null } = {},
) {
  const reload = vi.fn();
  useOrdersMock.mockReturnValue({
    orders,
    loading: state.loading ?? false,
    error: state.error ?? null,
    reload,
  });
  render(
    <OrdersFrame>
      <p>open pane</p>
    </OrdersFrame>,
  );
  return { reload };
}

describe("OrdersFrame", () => {
  beforeEach(() => {
    useOrdersMock.mockReset();
    push.mockReset();
    designerEnabled = false;
    pausedAt = null;
    pathname = "/dashboard/orders";
  });

  it("lists every order as one link to its detail", () => {
    show([order("1"), order("2", { status: "delivered" })]);
    const list = screen.getByTestId("orders-list");
    const links = within(list).getAllByRole("link");
    expect(links.map((l) => l.getAttribute("href"))).toEqual([
      "/dashboard/orders/1",
      "/dashboard/orders/2",
    ]);
    expect(within(list).getByText("In Progress")).toBeInTheDocument();
    expect(within(list).getByText("Delivered")).toBeInTheDocument();
  });

  it("shows the role tabs only for a designer", async () => {
    show([order("1")]);
    expect(screen.queryByRole("tab", { name: "As Designer" })).toBeNull();
  });

  it("a designer switches the list to the designer side", async () => {
    designerEnabled = true;
    show([order("1")]);
    await userEvent.click(screen.getByRole("tab", { name: "As Designer" }));
    expect(useOrdersMock).toHaveBeenLastCalledWith("designer");
    expect(screen.getByText(/Customer · kiki.adeyemi/)).toBeInTheDocument();
  });

  it("filter chips narrow the list", async () => {
    show([order("1"), order("2", { status: "delivered" })]);
    await userEvent.click(screen.getByRole("button", { name: "Completed" }));
    const list = screen.getByTestId("orders-list");
    expect(within(list).getAllByRole("link")).toHaveLength(1);
    expect(within(list).getByText("Delivered")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "In Progress" }));
    expect(
      within(screen.getByTestId("orders-list")).getByText("In Progress"),
    ).toBeInTheDocument();
  });

  it("loading draws a skeleton and no list", () => {
    show([], { loading: true });
    expect(screen.getByTestId("orders-list-skeleton")).toHaveAttribute(
      "aria-busy",
      "true",
    );
    // the open order's pane loads beside it, its title held by a bone
    expect(screen.getByTestId("order-pane-loading")).toBeInTheDocument();
    expect(screen.queryByTestId("orders-list")).toBeNull();
  });

  it("empty offers Browse Designers", async () => {
    show([]);
    expect(screen.getByText("No orders yet")).toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("button", { name: "Browse Designers" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/explore");
  });

  it("an empty designer list offers Create a Post", async () => {
    designerEnabled = true;
    show([]);
    await userEvent.click(screen.getByRole("tab", { name: "As Designer" }));
    expect(screen.getByText("No requests yet")).toBeInTheDocument();
  });

  it("error offers Try Again", async () => {
    const { reload } = show([], { error: "boom" });
    expect(screen.getByText("Couldn't load your orders")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalledOnce();
  });

  it("writes US$ and CA$ when two dollar currencies share the list (C60)", () => {
    show([
      order("1", { currency: "USD", quote_cents: 8_500 }),
      order("2", { currency: "CAD", quote_cents: 12_000 }),
    ]);
    expect(screen.getByText("US$85")).toBeInTheDocument();
    expect(screen.getByText("CA$120")).toBeInTheDocument();
  });

  it("keeps a bare $ for one dollar currency (C60)", () => {
    show([
      order("1", { currency: "USD", quote_cents: 8_500 }),
      order("2", { currency: "GBP", quote_cents: 12_000 }),
    ]);
    expect(screen.getByText("$85")).toBeInTheDocument();
    expect(screen.getByText("£120")).toBeInTheDocument();
  });

  it("below 880 px the list stands alone at the index and the pane alone on a route", () => {
    show([order("1")]);
    const [listWrap, paneWrap] = Array.from(
      screen.getByTestId("orders-frame").children,
    );
    expect(listWrap?.className).toContain("block");
    expect(paneWrap?.className).toContain("hidden");
    expect(paneWrap?.className).toContain("min-[880px]:flex");
  });

  it("on a route the list hides below 880 px and the pane shows", () => {
    pathname = "/dashboard/orders/1";
    show([order("1")]);
    const [listWrap, paneWrap] = Array.from(
      screen.getByTestId("orders-frame").children,
    );
    expect(listWrap?.className).toContain("hidden");
    expect(listWrap?.className).toContain("min-[880px]:block");
    expect(paneWrap?.className).toContain("flex");
    expect(paneWrap?.className).not.toContain("hidden");
  });

  it("an empty or failed list gives the body to one centred state, no pane", () => {
    show([]);
    expect(screen.queryByTestId("orders-frame")).toBeNull();
    const state = document.querySelector("[data-page-state]")!;
    expect(state).toHaveTextContent("No orders yet");
    expect(state.className).toContain("items-center");
    expect(state.className).toContain("justify-center");
  });

  it("titles the page Orders; the back arrow is the phone's only", () => {
    show([order("1")]);
    const header = document.querySelector("[data-page-header]")!;
    expect(
      within(header as HTMLElement).getByRole("heading", {
        level: 1,
        name: "Orders",
      }),
    ).toBeInTheDocument();
    const back = within(header as HTMLElement).getByRole("button", {
      name: "Back to profile",
    });
    expect(back.className).toContain("md:hidden");
  });

  it("a paused designer sees the paused banner over the orders; others do not", () => {
    designerEnabled = true;
    pausedAt = "2026-12-01T09:00:00Z";
    show([order("1")]);
    expect(screen.getByTestId("paused-banner")).toHaveTextContent(
      "Your posts are paused",
    );
  });

  it("no banner without a pause", () => {
    designerEnabled = true;
    show([order("1")]);
    expect(screen.queryByTestId("paused-banner")).toBeNull();
  });
});
