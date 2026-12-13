import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type {
  VerificationKind,
  VerificationQueueItem,
  VerificationQueueState,
} from "@/models/entities/trade";
import { VerificationsView } from "./VerificationsView";
import { stubIntersection } from "@/components/ui/test-intersection";

afterEach(() => vi.unstubAllGlobals());

const showToast = vi.fn();
const reload = vi.fn();
const more = vi.fn();
const decide = vi.fn();
const push = vi.fn();
const asked = vi.fn();
let queue: {
  items: VerificationQueueItem[];
  hasMore: boolean;
  loading: boolean;
  loadingMore: boolean;
  moreFailed: boolean;
  error: boolean;
  forbidden: boolean;
};

vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("@/controllers/use-verifications", () => ({
  useVerificationQueue: (
    kind: VerificationKind,
    state: VerificationQueueState,
  ) => {
    asked(kind, state);
    return { ...queue, reload, more, decide };
  },
}));

function item(
  kind: VerificationKind,
  username: string,
  overrides: Partial<VerificationQueueItem> = {},
): VerificationQueueItem {
  return {
    kind,
    person: {
      id: `acc-${username}`,
      username,
      display_name: `Person ${username}`,
      avatar_url: null,
    },
    name: kind === "press" ? `Outlet ${username}` : `Store ${username}`,
    detail: {
      url: "https://outlet.example",
      role: kind === "press" ? "Fashion Editor" : "boutique",
      city: kind === "press" ? "" : "Lagos",
      country: "NG",
      about: `About ${username}`,
    },
    verification: {
      status: "pending",
      badge: false,
      evidence_url: "https://proof.example/page",
      evidence_note: `Note ${username}`,
      requested_at: new Date(Date.now() - 3_600_000).toISOString(),
      decided_at: null,
    },
    ...overrides,
  };
}

beforeEach(() => {
  for (const fn of [showToast, reload, more, decide, push, asked])
    fn.mockReset();
  decide.mockResolvedValue(undefined);
  queue = {
    items: [item("press", "ada"), item("press", "bola")],
    hasMore: false,
    loading: false,
    loadingMore: false,
    moreFailed: false,
    error: false,
    forbidden: false,
  };
});

describe("VerificationsView", () => {
  it("lists the outlet, the applicant, their details and the proof", () => {
    render(<VerificationsView />);
    const rows = screen.getAllByTestId("verification-row");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("Outlet ada");
    expect(rows[0]).toHaveTextContent("Person ada · @ada · requested");
    expect(rows[0]).toHaveTextContent("Role: Fashion Editor");
    expect(rows[0]).toHaveTextContent("About ada");
    expect(
      within(rows[0]).getByTestId("verification-evidence"),
    ).toHaveAttribute("href", "https://proof.example/page");
    expect(within(rows[0]).getByTestId("verification-note")).toHaveTextContent(
      "Note from the applicant: Note ada",
    );
    expect(asked).toHaveBeenLastCalledWith("press", "pending");
  });

  it("shows a buyer's store type and city, and never links a script address", () => {
    queue.items = [
      item("buyer", "cleo", {
        verification: {
          status: "pending",
          badge: false,
          evidence_url: "javascript:alert(1)",
          requested_at: null,
          decided_at: null,
        },
      }),
    ];
    render(<VerificationsView />);
    const row = screen.getByTestId("verification-row");
    expect(row).toHaveTextContent("Store cleo");
    expect(row).toHaveTextContent("Boutique");
    expect(row).toHaveTextContent("Lagos, NG");
    expect(within(row).queryByTestId("verification-evidence")).toBeNull();
    expect(row).toHaveTextContent("Proof: javascript:alert(1)");
  });

  it("asks the queue for the kind and state the chips pick", () => {
    render(<VerificationsView />);
    fireEvent.click(screen.getByRole("button", { name: "Buyers" }));
    expect(asked).toHaveBeenLastCalledWith("buyer", "pending");
    fireEvent.click(screen.getByRole("button", { name: "Rejected" }));
    expect(asked).toHaveBeenLastCalledWith("buyer", "rejected");
  });

  it("Approve decides at once with no note", async () => {
    render(<VerificationsView />);
    fireEvent.click(
      within(screen.getAllByTestId("verification-row")[0]).getByRole("button", {
        name: "Approve",
      }),
    );
    await waitFor(() =>
      expect(decide).toHaveBeenCalledWith(queue.items[0], "approve", ""),
    );
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith(
        expect.objectContaining({ kind: "success" }),
      ),
    );
  });

  it("Reject needs a note before it sends", async () => {
    render(<VerificationsView />);
    fireEvent.click(
      within(screen.getAllByTestId("verification-row")[1]).getByRole("button", {
        name: "Reject",
      }),
    );
    const dialog = await screen.findByRole("dialog");
    const confirm = within(dialog).getByRole("button", { name: "Reject" });
    expect(confirm).toBeDisabled();
    fireEvent.change(within(dialog).getByLabelText("Reason"), {
      target: { value: "  Link does not load  " },
    });
    expect(confirm).toBeEnabled();
    fireEvent.click(confirm);
    await waitFor(() =>
      expect(decide).toHaveBeenCalledWith(
        queue.items[1],
        "reject",
        "Link does not load",
      ),
    );
  });

  it("says so when someone else decided first, and rereads the list", async () => {
    decide.mockRejectedValue(
      new ApiError("verification_not_pending", "Nothing pending", 409),
    );
    render(<VerificationsView />);
    fireEvent.click(
      within(screen.getAllByTestId("verification-row")[0]).getByRole("button", {
        name: "Approve",
      }),
    );
    await waitFor(() => expect(reload).toHaveBeenCalled());
    expect(showToast).toHaveBeenCalledWith(
      expect.objectContaining({
        kind: "error",
        message: "Someone already decided this request.",
      }),
    );
  });

  it("has no buttons on a decided request and shows the note given", () => {
    queue.items = [
      item("press", "dee", {
        verification: {
          status: "rejected",
          badge: false,
          decision_note: "Link does not load",
          requested_at: null,
          decided_at: null,
        },
      }),
    ];
    render(<VerificationsView />);
    const row = screen.getByTestId("verification-row");
    expect(within(row).queryAllByRole("button")).toHaveLength(0);
    expect(row).toHaveTextContent("Told the applicant: Link does not load");
  });

  it("explains a non-staff sign-in and an empty list", () => {
    queue = { ...queue, forbidden: true, items: [] };
    const { unmount } = render(<VerificationsView />);
    expect(
      screen.getByText("Verifications are for Apparule staff"),
    ).toBeInTheDocument();
    unmount();
    queue = { ...queue, forbidden: false, items: [] };
    render(<VerificationsView />);
    expect(screen.getByText("No requests in this list.")).toBeInTheDocument();
  });

  it("reads the next page as the end of the list scrolls in", async () => {
    const watch = stubIntersection();
    queue = { ...queue, hasMore: true };
    render(<VerificationsView />);
    await watch.enter();
    expect(more).toHaveBeenCalledTimes(1);
  });

  it("a failed next page shows Try Again, which reads it again", () => {
    stubIntersection();
    queue = { ...queue, hasMore: true, moreFailed: true };
    render(<VerificationsView />);
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(more).toHaveBeenCalledTimes(1);
  });
});
