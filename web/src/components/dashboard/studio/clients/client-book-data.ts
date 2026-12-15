// Read model of the client book: the words a row and a card say, and the
// weight the capture asks for (R38). Pure, so every line is tested.
import { CM_PER_IN } from "@/lib/format";
import type { UnitSystem } from "@/lib/height";
import type {
  Client,
  ClientConsentState,
  ClientSession,
  ClientSort,
  MeasurementShare,
} from "@/models/entities/client-book";
import { measuredPhrase } from "@/components/dashboard/vault/vault-data";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export const SORT_OPTIONS: { value: ClientSort; label: string }[] = [
  { value: "name", label: N_("Name") },
  { value: "measured", label: N_("Last Measured") },
  { value: "orders", label: N_("Most Orders") },
  { value: "added", label: N_("Recently Added") },
];

/** "Measured 3 days ago", or that nothing has been taken yet. */
export function measuredLine(
  client: Pick<Client, "measured_at">,
  now?: Date,
): string {
  return client.measured_at
    ? measuredPhrase(client.measured_at, now)
    : tNow("Not measured yet");
}

/** The contact, or the line that asks for one. */
export function contactLine(client: Pick<Client, "contact">): string {
  return client.contact.trim() || tNow("No contact saved");
}

/** The share state a card names; null when the client is not linked. */
export function shareBadge(client: Pick<Client, "share">): string | null {
  switch (client.share?.status) {
    case "active":
      return tNow("Shared");
    case "pending":
      return tNow("Asked");
    default:
      return null;
  }
}

/** The word for where a client's consent link stands. */
export function consentLabel(state: ClientConsentState): string {
  switch (state) {
    case "pending":
      return tNow("Pending");
    case "granted":
      return tNow("Consented");
    case "declined":
      return tNow("Declined");
    case "withdrawn":
      return tNow("Withdrawn");
    case "expired":
      return tNow("Expired");
    case "suspended":
      return tNow("Under review");
    case "needs_agreement":
      return tNow("Needs a new agreement");
  }
}

/** The consent state a card names; null when the client was never asked. */
export function consentBadge(client: Pick<Client, "consent">): string | null {
  return client.consent ? consentLabel(client.consent.state) : null;
}

/** Whether measuring the client and sending their copy wait for their agreement (the API refuses both). */
export function awaitsConsent(client: Pick<Client, "consent">): boolean {
  return client.consent !== null && client.consent.state !== "granted";
}

export function ordersLine(count: number): string {
  return count === 0
    ? tNow("No orders")
    : count === 1
      ? tNow("1 order")
      : tNow("{count} orders", { count: count });
}

/** Where a session's numbers came from, in the words a history row uses. */
export function sourceLabel(
  session: Pick<ClientSession, "source" | "method">,
): string {
  if (session.source === "shared") return tNow("Shared by the client");
  return session.method === "manual"
    ? tNow("Typed by you")
    : tNow("Photos you took");
}

const LB_PER_KG = 2.20462;

function weightText(kg: number, system: UnitSystem): string {
  return system === "metric"
    ? tNow("{value} kg", { value: kg.toFixed(1) })
    : tNow("{value} lb", { value: (kg * LB_PER_KG).toFixed(0) });
}

/** "170.0 cm · 68.0 kg" for a capture, empty for typed values. */
export function bodyLine(session: ClientSession, system: UnitSystem): string {
  const parts: string[] = [];
  if (session.input_height_cm !== null) {
    parts.push(
      system === "metric"
        ? `${session.input_height_cm.toFixed(0)} cm`
        : `${(session.input_height_cm / CM_PER_IN).toFixed(1)} in`,
    );
  }
  if (session.input_weight_kg !== null) {
    parts.push(weightText(session.input_weight_kg, system));
  }
  return parts.join(" · ");
}

/** A weight-less capture says it is less accurate (R38). */
export function accuracyNote(session: ClientSession): string | null {
  return session.method !== "manual" &&
    session.source === "tailor" &&
    session.input_weight_kg === null
    ? tNow("Taken without weight, so a little less accurate.")
    : null;
}

/** The line a client reads for a designer's request or share. */
export function shareLine(share: MeasurementShare): string {
  switch (share.status) {
    case "pending":
      return share.requested_by === "designer"
        ? tNow("Asked to see your measurements")
        : tNow("Waiting for the designer");
    case "active":
      return tNow("Can see your newest measurements");
    case "revoked":
      return tNow("Stopped");
    default:
      return tNow("Declined");
  }
}
