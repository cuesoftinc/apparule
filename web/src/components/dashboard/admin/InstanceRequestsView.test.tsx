import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import type { InstanceRequestStatus, StaffInstanceRequest } from "@/models";
import { InstanceRequestsView } from "./InstanceRequestsView";

const showToast = vi.fn();
const reload = vi.fn();
const more = vi.fn();
const setStatus = vi.fn();
const push = vi.fn();
let queue: {
  items: StaffInstanceRequest[];
  hasMore: boolean;
  loading: boolean;
  loadingMore: boolean;
  error: boolean;
  forbidden: boolean;
};

vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("@/controllers/use-instance-queue", () => ({
  useInstanceQueue: () => ({ ...queue, reload, more, setStatus }),
}));

const ago = (hours: number) =>
  new Date(Date.now() - hours * 3_600_000).toISOString();

function request(
  id: string,
  status: InstanceRequestStatus,
  overrides: Partial<StaffInstanceRequest> = {},
): StaffInstanceRequest {
  return {
    id,
    status,
    notes: `Notes for ${id}`,
    instance_url: "",
    staff_note: "",
    created_at: ago(5),
    updated_at: ago(5),
    requester: {
      account_id: `acc-${id}`,
      username: `user.${id}`,
      display_name: `Person ${id}`,
      email: `${id}@example.com`,
    },
    ...overrides,
  };
}

beforeEach(() => {
  showToast.mockReset();
  reload.mockReset();
  more.mockReset();
  push.mockReset();
  setStatus.mockReset();
  setStatus.mockResolvedValue(undefined);
  queue = {
    items: [
      request("a", "queued"),
      request("b", "provisioning"),
      request("c", "active", { instance_url: "https://studio.example.com" }),
      request("d", "rejected", { staff_note: "Out of scope" }),
    ],
    hasMore: false,
    loading: false,
    loadingMore: false,
    error: false,
    forbidden: false,
  };
});

describe("InstanceRequestsView list", () => {
  it("shows the open requests first, with who asked and what they wrote", () => {
    render(<InstanceRequestsView />);
    const rows = screen.getAllByTestId("instance-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Person a");
    expect(rows[0]).toHaveTextContent("@user.a · a@example.com");
    expect(rows[0]).toHaveTextContent("Notes for a");
    expect(within(rows[0]).getByTestId("instance-status")).toHaveTextContent(
      "Queued",
    );
  });

  it("the Active filter lists the address, Closed lists the reason", () => {
    render(<InstanceRequestsView />);
    fireEvent.click(screen.getByRole("button", { name: "Active" }));
    const active = screen.getAllByTestId("instance-row");
    expect(active).toHaveLength(1);
    expect(
      within(active[0]).getByRole("link", {
        name: "https://studio.example.com",
      }),
    ).toHaveAttribute("href", "https://studio.example.com");
    fireEvent.click(screen.getByRole("button", { name: "Closed" }));
    expect(screen.getByTestId("instance-row")).toHaveTextContent(
      "Told the requester: Out of scope",
    );
    fireEvent.click(screen.getByRole("button", { name: "All" }));
    expect(screen.getAllByTestId("instance-row")).toHaveLength(4);
  });

  it("each row offers only the moves its status allows", () => {
    render(<InstanceRequestsView />);
    const [queued, provisioning] = screen.getAllByTestId("instance-row");
    const names = (row: HTMLElement) =>
      within(row)
        .getAllByRole("button")
        .map((b) => b.textContent);
    expect(names(queued)).toEqual([
      "Start Provisioning",
      "Reject",
      "Cancel Request",
    ]);
    expect(names(provisioning)).toEqual([
      "Mark Active",
      "Reject",
      "Cancel Request",
    ]);
    fireEvent.click(screen.getByRole("button", { name: "Closed" }));
    expect(
      within(screen.getByTestId("instance-row")).queryAllByRole("button"),
    ).toHaveLength(0);
  });

  it("Load More reads the next page", () => {
    queue = { ...queue, hasMore: true };
    render(<InstanceRequestsView />);
    fireEvent.click(screen.getByRole("button", { name: "Load More" }));
    expect(more).toHaveBeenCalledTimes(1);
  });

  it("Back returns to Moderation", () => {
    render(<InstanceRequestsView />);
    fireEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(push).toHaveBeenCalledWith("/dashboard/admin/moderation");
  });
});

describe("InstanceRequestsView moves", () => {
  it("Start Provisioning confirms and tells the requester", async () => {
    render(<InstanceRequestsView />);
    fireEvent.click(screen.getByRole("button", { name: "Start Provisioning" }));
    fireEvent.click(screen.getByRole("button", { name: "Confirm" }));
    await waitFor(() =>
      expect(setStatus).toHaveBeenCalledWith("a", { status: "provisioning" }),
    );
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "success",
        message: "Request updated. The requester is told.",
      }),
    );
  });

  it("Mark Active needs a web address before it can be confirmed", async () => {
    render(<InstanceRequestsView />);
    const row = screen.getAllByTestId("instance-row")[1];
    fireEvent.click(within(row).getByRole("button", { name: "Mark Active" }));
    const confirm = screen.getByRole("button", { name: "Confirm" });
    expect(confirm).toBeDisabled();
    const address = screen.getByRole("textbox", { name: "Instance address" });
    fireEvent.change(address, { target: { value: "studio.example.com" } });
    expect(
      screen.getByText("Use an address that starts with http:// or https://"),
    ).toBeInTheDocument();
    expect(confirm).toBeDisabled();
    fireEvent.change(address, {
      target: { value: "https://studio.example.com" },
    });
    expect(confirm).toBeEnabled();
    fireEvent.change(
      screen.getByRole("textbox", { name: "Note to the requester" }),
      {
        target: { value: "Welcome" },
      },
    );
    fireEvent.click(confirm);
    await waitFor(() =>
      expect(setStatus).toHaveBeenCalledWith("b", {
        status: "active",
        instance_url: "https://studio.example.com",
        note: "Welcome",
      }),
    );
  });

  it("Reject needs a reason", async () => {
    render(<InstanceRequestsView />);
    fireEvent.click(
      within(screen.getAllByTestId("instance-row")[0]).getByRole("button", {
        name: "Reject",
      }),
    );
    const confirm = screen.getByRole("button", { name: "Confirm" });
    expect(confirm).toBeDisabled();
    fireEvent.change(screen.getByRole("textbox", { name: "Reason" }), {
      target: { value: "Out of scope" },
    });
    fireEvent.click(confirm);
    await waitFor(() =>
      expect(setStatus).toHaveBeenCalledWith("a", {
        status: "rejected",
        note: "Out of scope",
      }),
    );
  });

  it("a failed move shows an error and reloads the list", async () => {
    setStatus.mockRejectedValue(new Error("boom"));
    render(<InstanceRequestsView />);
    fireEvent.click(screen.getByRole("button", { name: "Start Provisioning" }));
    fireEvent.click(screen.getByRole("button", { name: "Confirm" }));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn’t update the request — try again.",
      }),
    );
    expect(reload).toHaveBeenCalledTimes(1);
  });
});

describe("InstanceRequestsView states", () => {
  it("loading is a skeleton with no rows", () => {
    queue = { ...queue, items: [], loading: true };
    render(<InstanceRequestsView />);
    expect(screen.getByRole("status", { name: "Loading" })).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(screen.queryAllByTestId("instance-row")).toHaveLength(0);
  });

  it("an empty queue says so", () => {
    queue = { ...queue, items: [] };
    render(<InstanceRequestsView />);
    expect(screen.getByText("No instance requests")).toBeInTheDocument();
  });

  it("an empty filter says so", () => {
    queue = { ...queue, items: [request("c", "active")] };
    render(<InstanceRequestsView />);
    expect(screen.getByText("Nothing in this list.")).toBeInTheDocument();
  });

  it("an error offers Try Again", () => {
    queue = { ...queue, items: [], error: true };
    render(<InstanceRequestsView />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t load the instance requests",
    );
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("a non-staff account sees no access and no queue", () => {
    queue = { ...queue, items: [], forbidden: true };
    render(<InstanceRequestsView />);
    expect(
      screen.getByText("Instance requests are for Apparule staff"),
    ).toBeInTheDocument();
    expect(screen.queryAllByTestId("instance-row")).toHaveLength(0);
  });
});
