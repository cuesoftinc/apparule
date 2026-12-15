import { describe, expect, it } from "vitest";
import type {
  Client,
  ClientSession,
  MeasurementShare,
} from "@/models/entities/client-book";
import {
  accuracyNote,
  awaitsConsent,
  bodyLine,
  consentBadge,
  contactLine,
  measuredLine,
  ordersLine,
  shareBadge,
  shareLine,
  sourceLabel,
} from "./client-book-data";

const session = (over: Partial<ClientSession>): ClientSession => ({
  id: "s",
  source: "tailor",
  method: "mediapipe_2d_v2",
  status: "complete",
  input_height_cm: 170,
  input_weight_kg: null,
  measurements: [],
  created_at: "2026-12-01T00:00:00Z",
  ...over,
});

describe("client rows", () => {
  it("says when a client was last measured, or that none was", () => {
    const now = new Date("2026-12-09T12:00:00Z");
    expect(measuredLine({ measured_at: null })).toBe("Not measured yet");
    expect(measuredLine({ measured_at: "2026-12-06T10:00:00Z" }, now)).toBe(
      "Measured 3 days ago",
    );
  });

  it("asks for a contact when there is none", () => {
    expect(contactLine({ contact: "+234 800" })).toBe("+234 800");
    expect(contactLine({ contact: "  " })).toBe("No contact saved");
  });

  it("counts orders", () => {
    expect([0, 1, 4].map(ordersLine)).toEqual([
      "No orders",
      "1 order",
      "4 orders",
    ]);
  });

  it("badges only a live link", () => {
    const share = (status: string) =>
      ({ share: { status } }) as unknown as Pick<Client, "share">;
    expect(shareBadge(share("active"))).toBe("Shared");
    expect(shareBadge(share("pending"))).toBe("Asked");
    expect(shareBadge(share("revoked"))).toBeNull();
    expect(shareBadge({ share: null })).toBeNull();
  });
});

describe("history rows", () => {
  it("names where each session came from", () => {
    expect(sourceLabel({ source: "shared", method: "manual" })).toBe(
      "Shared by the client",
    );
    expect(sourceLabel({ source: "tailor", method: "manual" })).toBe(
      "Typed by you",
    );
    expect(sourceLabel({ source: "tailor", method: "mediapipe_2d_v2" })).toBe(
      "Photos you took",
    );
  });

  it("writes height and weight in the unit in use", () => {
    const s = session({ input_height_cm: 170, input_weight_kg: 68 });
    expect(bodyLine(s, "metric")).toBe("170 cm · 68.0 kg");
    expect(bodyLine(s, "imperial")).toBe("66.9 in · 150 lb");
    expect(bodyLine(session({ input_height_cm: null }), "metric")).toBe("");
  });

  it("says a photo capture without weight is less accurate (R38)", () => {
    expect(accuracyNote(session({}))).toMatch(/less accurate/);
    expect(accuracyNote(session({ input_weight_kg: 70 }))).toBeNull();
    expect(accuracyNote(session({ method: "manual" }))).toBeNull();
    expect(accuracyNote(session({ source: "shared" }))).toBeNull();
  });
});

describe("a client's view of a share", () => {
  const s = (status: string, requested_by: string) =>
    ({ status, requested_by }) as unknown as MeasurementShare;
  it("reads each state", () => {
    expect(shareLine(s("pending", "designer"))).toBe(
      "Asked to see your measurements",
    );
    expect(shareLine(s("active", "client"))).toBe(
      "Can see your newest measurements",
    );
    expect(shareLine(s("revoked", "client"))).toBe("Stopped");
    expect(shareLine(s("declined", "designer"))).toBe("Declined");
  });
});

describe("a client's consent link", () => {
  const consent = (state: NonNullable<Client["consent"]>["state"]) => ({
    state,
    channel: "email" as const,
    measures: ["bust"],
    text_version: null,
    answered_by: null,
    requested_at: "2026-12-01T00:00:00Z",
    expires_at: "2026-12-08T00:00:00Z",
    decided_at: null,
    withdrawn_at: null,
  });

  it("names the state, and nothing for a client nobody asked", () => {
    expect(consentBadge({ consent: null })).toBeNull();
    expect(consentBadge({ consent: consent("pending") })).toBe("Pending");
    expect(consentBadge({ consent: consent("granted") })).toBe("Consented");
    expect(consentBadge({ consent: consent("declined") })).toBe("Declined");
    expect(consentBadge({ consent: consent("withdrawn") })).toBe("Withdrawn");
    expect(consentBadge({ consent: consent("expired") })).toBe("Expired");
  });

  it("holds measuring and copies until the client agrees", () => {
    expect(awaitsConsent({ consent: null })).toBe(false);
    expect(awaitsConsent({ consent: consent("granted") })).toBe(false);
    for (const state of [
      "pending",
      "declined",
      "withdrawn",
      "expired",
    ] as const) {
      expect(awaitsConsent({ consent: consent(state) })).toBe(true);
    }
  });
});
