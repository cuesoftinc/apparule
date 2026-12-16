package model

import "time"

// StaffMoneyOutcome is a money decision that needs a human, as staff read it:
// what happened, on which order (or ad campaign), and for how much.
type StaffMoneyOutcome struct {
	ID string `json:"id"`
	// Kind is mismatch, charge_rejected, payout_failed, refund_failed, ad_charge_rejected or ad_refund_failed,
	// or the kind of an outcome flagged refund_needed or not_applied.
	Kind        string  `json:"kind"`
	Attention   *string `json:"attention"`
	Reason      *string `json:"reason"`
	OrderID     *string `json:"order_id"`
	OrderNumber *string `json:"order_number"`
	CampaignID  *string `json:"campaign_id"`
	// AmountCents is the amount the outcome names, else the order's held payment.
	AmountCents  *int64     `json:"amount_cents"`
	Currency     *string    `json:"currency"`
	CreatedAt    time.Time  `json:"created_at"`
	ResolvedAt   *time.Time `json:"resolved_at"`
	ResolvedNote *string    `json:"resolved_note"`
	// CanResend is true on a failed payout of a delivered order: staff may resend it (POST /moderation/money/{id}/resend-payout).
	CanResend bool `json:"can_resend"`
	// CheckProviderFirst is true on a failed payout whose failure may have gone out (a timeout, a provider error): staff
	// look at the provider before anything is sent again, and there is no resend button.
	CheckProviderFirst bool `json:"check_provider_first"`
}
