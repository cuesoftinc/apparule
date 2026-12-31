// The client page: a client the API cannot find says so and leads back to the book.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const push = vi.fn();
const useClient = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn() }),
}));
vi.mock("@/controllers/use-client-book", () => ({
  useClient: () => useClient(),
}));
const capture = vi.hoisted(() => ({ pending: null as unknown }));
vi.mock("@/controllers/use-capture", () => ({ useCapture: () => capture }));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account: { id: "designer-1" } }),
}));
vi.mock("@/controllers/use-units", () => ({
  useUnits: () => ({ system: "metric" }),
}));
vi.mock("../../toast-context", () => ({
  useToasts: () => ({ showToast: vi.fn() }),
}));

import type { ClientDetail } from "@/models/entities/client-book";
import { readMeasureDraft, writeMeasureDraft } from "@/lib/measure-draft";
import { ClientDetailView } from "./ClientDetailView";

const state = (over: Record<string, unknown> = {}) => ({
  detail: null,
  loading: false,
  error: true,
  notFound: false,
  reload: vi.fn(),
  ...over,
});

describe("ClientDetailView", () => {
  beforeEach(() => {
    push.mockReset();
    useClient.mockReset();
  });

  it("a missing client says it is not available and leads back to the book", async () => {
    useClient.mockReturnValue(state({ notFound: true }));
    render(<ClientDetailView clientId="nobody" />);
    expect(screen.getByText("This client isn’t available")).toBeInTheDocument();
    expect(screen.queryByText("Couldn’t load this client")).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to Clients" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/studio/clients");
  });

  it("any other failure keeps the retry state", () => {
    useClient.mockReturnValue(state());
    render(<ClientDetailView clientId="c1" />);
    expect(screen.getByText("Couldn’t load this client")).toBeInTheDocument();
    expect(screen.queryByText("This client isn’t available")).toBeNull();
  });

  const detail = (over: Partial<ClientDetail> = {}): ClientDetail => ({
    id: "c1",
    name: "Zainab Bello",
    contact: "zainab@example.com",
    notes: "",
    template: "women",
    origin: "manual",
    share: null,
    consent: null,
    measured_at: null,
    session_count: 0,
    order_count: 0,
    created_at: "2026-11-01T00:00:00Z",
    updated_at: "2026-11-01T00:00:00Z",
    latest: [],
    sessions: [],
    orders: [],
    ...over,
  });
  const consent = (
    state: NonNullable<ClientDetail["consent"]>["state"],
  ): NonNullable<ClientDetail["consent"]> => ({
    state,
    channel: "email",
    measures: ["bust"],
    text_version: state === "granted" ? "1" : null,
    answered_by: state === "granted" ? "self" : null,
    requested_at: "2026-12-01T00:00:00Z",
    expires_at: "2026-12-08T00:00:00Z",
    decided_at: state === "granted" ? "2026-12-02T00:00:00Z" : null,
    withdrawn_at: null,
  });
  const loaded = (d: ClientDetail, over: Record<string, unknown> = {}) =>
    useClient.mockReturnValue(
      state({
        detail: d,
        error: false,
        askConsent: vi.fn(),
        cancelConsent: vi.fn(),
        ...over,
      }),
    );

  it("asks a client nobody asked, listing the template's measurements in the dialog", async () => {
    const askConsent = vi.fn().mockResolvedValue(undefined);
    loaded(detail(), { askConsent });
    render(<ClientDetailView clientId="c1" />);

    expect(screen.getByTestId("client-consent-state")).toHaveTextContent(
      "Not asked",
    );
    await userEvent.click(screen.getByTestId("consent-ask"));
    const list = await screen.findByTestId("ask-consent-measures");
    expect(list).toHaveTextContent("Shoulder");
    expect(list).toHaveTextContent("Waist");
    await userEvent.click(screen.getByTestId("ask-consent-send"));
    expect(askConsent).toHaveBeenCalledTimes(1);
    expect(askConsent.mock.calls[0]?.[0]).toContain("waist");
  });

  it("holds measuring until the client agrees, and offers cancel while pending", async () => {
    const cancelConsent = vi.fn().mockResolvedValue(undefined);
    loaded(detail({ consent: consent("pending") }), { cancelConsent });
    render(<ClientDetailView clientId="c1" />);

    expect(screen.getByTestId("client-consent-state")).toHaveTextContent(
      "Pending",
    );
    expect(screen.getByTestId("client-measure")).toBeDisabled();
    expect(screen.getByTestId("client-consent-required")).toHaveTextContent(
      "Zainab Bello hasn’t agreed yet",
    );
    await userEvent.click(screen.getByTestId("consent-cancel"));
    expect(cancelConsent).toHaveBeenCalled();
  });

  // The API files both as "pipeline"; only the session's method differs.
  const measured = (method: string) => {
    const value = {
      id: "m1",
      session_id: "s1",
      name: "waist",
      value_cm: 74.5,
      source: "pipeline" as const,
      confidence: null,
    };
    return detail({
      latest: [value],
      sessions: [
        {
          id: "s1",
          source: "tailor",
          method,
          status: "complete",
          input_height_cm: 170,
          input_weight_kg: null,
          measurements: [value],
          created_at: "2026-12-01T00:00:00Z",
        },
      ],
    });
  };

  it("marks values read from photos as an estimate, and typed ones not", () => {
    const marked = (method: string) => {
      loaded(measured(method));
      const { container, unmount } = render(<ClientDetailView clientId="c1" />);
      const text = container.textContent ?? "";
      unmount();
      return text.includes("Estimated from a photo. Confirm with a tape.");
    };
    expect(marked("mediapipe_2d_v2")).toBe(true);
    expect(marked("manual")).toBe(false);
  });

  it("starts the typed form with typed values, never a photo reading", async () => {
    const waist = async (method: string) => {
      loaded({ ...measured(method), consent: consent("granted") });
      const { unmount } = render(<ClientDetailView clientId="c1" />);
      await userEvent.click(screen.getByTestId("client-measure"));
      await userEvent.click(screen.getByTestId("capture-option-manual-entry"));
      const { value } =
        await screen.findByTestId<HTMLInputElement>("manual-waist");
      unmount();
      return value;
    };
    expect(await waist("mediapipe_2d_v2")).toBe("");
    expect(await waist("manual")).not.toBe("");
  });

  it("a length the client took to the floor is not copied into the designer's form, nor sent to Swaves in silence", async () => {
    const d = measured("manual");
    const trouser = {
      ...d.sessions[0]!.measurements[0]!,
      id: "t",
      name: "trouser_length",
      value_cm: 104,
      to_floor: true,
    };
    d.sessions[0]!.measurements.push(trouser);
    d.latest = [...d.latest, trouser];
    loaded({ ...d, consent: consent("granted") });
    render(<ClientDetailView clientId="c1" />);
    expect(screen.getByTestId("client-swaves-left-out")).toHaveTextContent(
      "Left out: Trouser length, to the floor",
    );
    await userEvent.click(screen.getByTestId("client-measure"));
    await userEvent.click(screen.getByTestId("capture-option-manual-entry"));
    expect(await screen.findByTestId("manual-trouser_length")).toHaveValue("");
    expect(screen.queryByTestId("howto-trouser_length")).toBeNull();
  });

  it("the review after a scan marks a reading that is less certain", () => {
    const d = measured("mediapipe_2d_v2");
    const [first] = d.sessions[0]!.measurements;
    capture.pending = {
      ...d.sessions[0]!,
      measurements: [
        {
          ...first!,
          id: "s",
          name: "shoulder",
          value_cm: 35,
          less_certain: true,
        },
        { ...first!, id: "h", name: "hip", value_cm: 99 },
      ],
    };
    loaded({ ...d, consent: consent("granted") });
    render(<ClientDetailView clientId="c1" />);
    const review = screen.getByTestId("client-capture-review");
    capture.pending = null;
    expect(within(review).getAllByTestId("less-certain")).toHaveLength(1);
    expect(within(review).getByTestId("less-certain-note")).toHaveTextContent(
      "This one is less certain. You may want to confirm it.",
    );
    expect(review).toHaveTextContent("35.0 cm");
    expect(review).toHaveTextContent("Hip99.0 cm");
  });

  it("deleting a client removes what was typed for them on this device", async () => {
    const remove = vi.fn().mockResolvedValue(undefined);
    window.localStorage.clear();
    writeMeasureDraft("designer-1.c1", {
      valuesCm: { waist: 81 },
      heightCm: 170,
    });
    writeMeasureDraft("designer-1.c2", {
      valuesCm: { waist: 70 },
      heightCm: 160,
    });
    loaded(detail(), { remove });
    render(<ClientDetailView clientId="c1" />);
    await userEvent.click(screen.getByRole("button", { name: /^Delete/ }));
    await userEvent.click(screen.getByTestId("client-delete-confirm"));
    await vi.waitFor(() => expect(push).toHaveBeenCalled());
    expect(readMeasureDraft("designer-1.c1")).toBeNull();
    expect(readMeasureDraft("designer-1.c2")).not.toBeNull();
  });

  it("lets a client who agreed be measured and offers nothing more to ask", () => {
    loaded(detail({ consent: consent("granted") }));
    render(<ClientDetailView clientId="c1" />);
    expect(screen.getByTestId("client-consent-state")).toHaveTextContent(
      "Consented",
    );
    expect(screen.getByTestId("client-measure")).toBeEnabled();
    expect(screen.queryByTestId("consent-ask")).toBeNull();
  });

  it("shows what a re-created client inherits, with the date asking opens, and no Ask during the cooling-off", () => {
    loaded(
      detail({
        consent: {
          ...consent("declined"),
          inherited: true,
          ask_again_after: "2026-12-22T10:00:00Z",
        },
      }),
    );
    const view = render(<ClientDetailView clientId="c1" />);
    expect(screen.getByTestId("client-consent-state")).toHaveTextContent(
      "Declined",
    );
    expect(screen.getByTestId("consent-ask-after")).toHaveTextContent(
      "You can ask again after",
    );
    expect(screen.queryByTestId("consent-ask")).not.toBeInTheDocument();
    view.unmount();

    loaded(
      detail({ consent: { ...consent("needs_agreement"), inherited: true } }),
    );
    render(<ClientDetailView clientId="c1" />);
    expect(screen.getByTestId("client-consent-state")).toHaveTextContent(
      "Needs a new agreement",
    );
    expect(screen.getByTestId("consent-ask")).toBeInTheDocument();
  });

  it("offers Ask Again after a no and shows no panel for a client who shares from an account", () => {
    loaded(detail({ consent: consent("declined") }));
    const view = render(<ClientDetailView clientId="c1" />);
    expect(screen.getByTestId("consent-ask")).toHaveTextContent("Ask Again");
    view.unmount();

    loaded(
      detail({
        share: {
          id: "s1",
          status: "active",
          requested_by: "client",
          username: "kiki",
          display_name: "Kiki",
          avatar_url: null,
          consented_at: null,
          revoked_at: null,
        },
      }),
    );
    render(<ClientDetailView clientId="c1" />);
    expect(screen.queryByTestId("client-consent-panel")).toBeNull();
  });
});
