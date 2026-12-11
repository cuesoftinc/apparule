// A press account's way into a ticketed show (R122).
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import type { PressAccess } from "@/models/entities/trade";
import { PressAccessPanel } from "./PressAccessPanel";
import { TicketGate } from "./LiveScale";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));
const hooks = vi.hoisted(() => ({ usePressAccess: vi.fn() }));
vi.mock("@/controllers/use-trade", () => hooks);
const roles = vi.hoisted(() => ({ useRoles: vi.fn() }));
vi.mock("@/controllers/use-roles", () => roles);

const request = vi.fn();
const access = (over: Partial<PressAccess> = {}): PressAccess => ({
  event_id: "event-9",
  verified: true,
  state: "none",
  can_request: true,
  accreditation_id: null,
  pass_code: null,
  ...over,
});
const load = (data: PressAccess | null, busy = false, failure = null) =>
  hooks.usePressAccess.mockReturnValue({
    state: data ? { status: "ready", data } : { status: "loading" },
    reload: vi.fn(),
    busy,
    failure,
    request,
  });

beforeEach(() => {
  vi.clearAllMocks();
  roles.useRoles.mockReturnValue({ isPress: true });
  request.mockResolvedValue(true);
});

describe("PressAccessPanel", () => {
  it("draws nothing for an account without the press role", () => {
    roles.useRoles.mockReturnValue({ isPress: false });
    load(access());
    const { container } = render(
      <PressAccessPanel liveId="live-1" onApproved={vi.fn()} />,
    );
    expect(container).toBeEmptyDOMElement();
  });

  it("draws nothing where the server runs no press accounts", () => {
    load(access());
    const { container } = render(
      <CapabilitiesProvider
        initial={{ ...ALL_CAPABILITIES, press_buyers: false }}
      >
        <PressAccessPanel liveId="live-1" onApproved={vi.fn()} />
      </CapabilitiesProvider>,
    );
    expect(container).toBeEmptyDOMElement();
  });

  it("sends the request with the note and the event, then closes the sheet", async () => {
    load(access());
    render(<PressAccessPanel liveId="live-1" onApproved={vi.fn()} />);
    fireEvent.click(
      screen.getByRole("button", { name: "Request Press Access" }),
    );
    const dialog = await screen.findByRole("dialog");
    fireEvent.change(screen.getByLabelText("Note for the Organiser"), {
      target: { value: " Covering for Vogue " },
    });
    fireEvent.click(screen.getByRole("button", { name: "Send Request" }));
    await waitFor(() =>
      expect(request).toHaveBeenCalledWith("event-9", "Covering for Vogue"),
    );
    await waitFor(() => expect(dialog).not.toBeInTheDocument());
  });

  it("says staff must verify the account first, with a way to the press settings", () => {
    load(access({ verified: false, can_request: false }));
    render(<PressAccessPanel liveId="live-1" onApproved={vi.fn()} />);
    expect(
      screen.getByText(
        "Staff must verify your press account before you can ask for access.",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Open Press Account" }),
    ).toHaveAttribute("href", "/dashboard/settings/press");
    expect(
      screen.queryByRole("button", { name: "Request Press Access" }),
    ).toBeNull();
  });

  it("shows a chip, and no button, while the request waits", () => {
    load(
      access({
        state: "requested",
        can_request: false,
        accreditation_id: "a1",
      }),
    );
    render(<PressAccessPanel liveId="live-1" onApproved={vi.fn()} />);
    expect(screen.getByTestId("press-access-requested")).toHaveTextContent(
      "Press Access Requested",
    );
    expect(
      screen.queryByRole("button", { name: "Request Press Access" }),
    ).toBeNull();
  });

  it("shows the host's note on a decline and lets the account ask again", () => {
    load(access({ state: "declined", decision_note: "Press list is full" }));
    render(<PressAccessPanel liveId="live-1" onApproved={vi.fn()} />);
    expect(screen.getByTestId("press-access-declined")).toHaveTextContent(
      "The host declined your press request: Press list is full",
    );
    expect(
      screen.getByRole("button", { name: "Request Press Access" }),
    ).toBeInTheDocument();
  });

  it("offers no request when the server says none can be made", () => {
    load(access({ state: "none", can_request: false }));
    render(<PressAccessPanel liveId="live-1" onApproved={vi.fn()} />);
    expect(
      screen.queryByRole("button", { name: "Request Press Access" }),
    ).toBeNull();
  });

  it("opens the stream again once, as soon as the request is approved", () => {
    load(
      access({ state: "approved", can_request: false, pass_code: "PRESS-1" }),
    );
    const onApproved = vi.fn();
    const { rerender } = render(
      <PressAccessPanel liveId="live-1" onApproved={onApproved} />,
    );
    expect(onApproved).toHaveBeenCalledTimes(1);
    rerender(<PressAccessPanel liveId="live-1" onApproved={onApproved} />);
    expect(onApproved).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole("button", { name: "Join the Stream" }));
    expect(onApproved).toHaveBeenCalledTimes(2);
  });
});

describe("TicketGate with press access", () => {
  it("keeps the ticket link and adds the press panel beneath", () => {
    load(access());
    render(
      <TicketGate
        title="Opening Night"
        eventId="event-9"
        back={{ label: "Back to runways", href: "/dashboard/live" }}
      >
        <PressAccessPanel liveId="live-1" onApproved={vi.fn()} />
      </TicketGate>,
    );
    expect(
      screen.getByRole("link", { name: "Get Ticket" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Request Press Access" }),
    ).toBeInTheDocument();
  });
});
