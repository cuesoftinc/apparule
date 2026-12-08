package ads

import "strings"

// PayToStart ends the approval notification of a campaign not paid yet. A
// client that may not buy promotion (a store build, buy_promotion false) is
// sent the sentence without it, so nothing it reads asks it to pay.
const PayToStart = ". Pay to start it"

// ApprovedUnpaid is the approval notification of an ad waiting for payment.
func ApprovedUnpaid(name string) string { return name + " was approved" + PayToStart }

// WithoutPayPrompt is a notification's text as a client that may not buy
// promotion reads it.
func WithoutPayPrompt(kind, text string) string {
	if kind != "ad_review" {
		return text
	}
	return strings.TrimSuffix(text, PayToStart)
}
