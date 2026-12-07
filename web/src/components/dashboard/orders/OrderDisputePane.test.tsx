// Open a dispute (Figma Web 06 · Order Detail · Dispute and Dispute Error).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { orderApi, orderAt, push } from "./pane-test-utils";

const useOrderMock = vi.fn();
vi.mock("@/controllers/use-orders", () => ({
  useOrder: (...a: unknown[]) => useOrderMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { OrderDisputePane } from "./OrderDisputePane";

function show(api: ReturnType<typeof orderApi>) {
  useOrderMock.mockReturnValue(api);
  render(<OrderDisputePane orderId="req-1" />);
  return api;
}

async function fill() {
  await userEvent.click(
    screen.getByRole("combobox", { name: "Dispute reason" }),
  );
  await userEvent.click(
    screen.getByRole("option", {
      name: "Outfit does not match my measurements",
    }),
  );
  await userEvent.type(
    screen.getByLabelText("Details"),
    "Sleeves are shorter.",
  );
}

describe("OrderDisputePane", () => {
  beforeEach(() => {
    useOrderMock.mockReset();
    push.mockReset();
  });

  it("needs a reason before it submits", () => {
    show(orderApi(orderAt("paid")));
    expect(screen.getByTestId("submit-dispute")).toBeDisabled();
    expect(
      screen.getByText("The designer and Apparule support will both see this."),
    ).toBeInTheDocument();
  });

  it("submits the reason and the details, then returns to the order", async () => {
    const api = show(orderApi(orderAt("paid")));
    await fill();
    await userEvent.click(screen.getByTestId("submit-dispute"));
    expect(api.dispute).toHaveBeenCalledWith(
      "size_wrong",
      "Sleeves are shorter.",
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-1");
  });

  it("a failed submit keeps the form and shows the error row", async () => {
    show(
      orderApi(orderAt("paid"), {
        dispute: vi.fn().mockRejectedValue(new Error("offline")),
      }),
    );
    await fill();
    await userEvent.click(screen.getByTestId("submit-dispute"));
    expect(
      await screen.findByText("Couldn't submit your dispute"),
    ).toBeInTheDocument();
    expect(screen.getByLabelText("Details")).toHaveValue(
      "Sleeves are shorter.",
    );
    expect(push).not.toHaveBeenCalled();
  });

  it("the back arrow returns to the order", async () => {
    show(orderApi(orderAt("paid")));
    await userEvent.click(
      screen.getByRole("button", { name: "Back to order" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-1");
  });
});
