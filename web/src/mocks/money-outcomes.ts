// TEST_MODE twin of GET /moderation/money and POST /moderation/money/{id}/resolve:
// the same rules and answers as api/common, so the staff table is built and
// looked at before the backend ships.
import type { Account, StaffMoneyOutcome } from "@/models";
import { MockApiError } from "./http";
import { daysAgo } from "./seed";

export interface MoneyHost {
  accountByUsername(username: string): Account;
}

const row = (
  over: Partial<StaffMoneyOutcome> & Pick<StaffMoneyOutcome, "id" | "kind">,
): StaffMoneyOutcome => ({
  attention: null,
  reason: null,
  order_id: null,
  order_number: null,
  campaign_id: null,
  amount_cents: null,
  currency: null,
  created_at: daysAgo(1),
  resolved_at: null,
  resolved_note: null,
  ...over,
});

export class MoneyOutcomes {
  private rows: StaffMoneyOutcome[] = [
    row({
      id: "mo-1",
      kind: "mismatch",
      reason: "missing_in_ledger",
      order_id: "req-apr-1042",
      order_number: "APR-1042",
      amount_cents: 3_000_000,
      currency: "NGN",
      created_at: daysAgo(3),
    }),
    row({
      id: "mo-2",
      kind: "refund_failed",
      attention: "refund_needed",
      reason: "provider_declined",
      order_id: "req-apr-1058",
      order_number: "APR-1058",
      amount_cents: 1_200_000,
      currency: "NGN",
      created_at: daysAgo(1),
    }),
    row({
      id: "mo-3",
      kind: "ad_charge_rejected",
      reason: "card_declined",
      campaign_id: "camp-7",
      amount_cents: 500_000,
      currency: "NGN",
      created_at: daysAgo(0.2),
    }),
  ];

  constructor(private readonly host: MoneyHost) {}

  private requireStaff(username: string) {
    if (!this.host.accountByUsername(username).is_staff) {
      throw new MockApiError("forbidden", "Moderation is staff-only", 403);
    }
  }

  /** Unresolved outcomes, longest waiting first. */
  list(username: string): StaffMoneyOutcome[] {
    this.requireStaff(username);
    return this.rows
      .filter((r) => r.resolved_at === null)
      .sort((a, b) => a.created_at.localeCompare(b.created_at))
      .map((r) => ({ ...r }));
  }

  resolve(id: string, username: string, note: string): StaffMoneyOutcome {
    this.requireStaff(username);
    const found = this.rows.find((r) => r.id === id);
    if (!found) throw new MockApiError("not_found", "Not found", 404);
    const text = note.trim();
    if (text.length < 1 || text.length > 500) {
      throw new MockApiError(
        "validation_failed",
        "note must be 1 to 500 characters",
        422,
      );
    }
    if (found.resolved_at !== null) {
      throw new MockApiError("already_resolved", "Already resolved", 409);
    }
    found.resolved_at = new Date().toISOString();
    found.resolved_note = text;
    return { ...found };
  }
}
