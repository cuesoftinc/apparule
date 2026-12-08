package ads

import "strings"

// PayToStart ends the approval notification of a campaign not paid yet. A
// client that may not buy promotion (a store build, buy_promotion false) is
// sent the sentence without it, so nothing it reads asks it to pay.
const PayToStart = ". Pay to start it"

// refundedFor joins the amount and the campaign in the refund notification.
const refundedFor = " of unspent budget was refunded for "

// ApprovedUnpaid is the approval notification of an ad waiting for payment.
func ApprovedUnpaid(name string) string { return name + " was approved" + PayToStart }

// Refunded is the notification of an ended ad's refund: amount is the
// refunded sum as shown, name the campaign's.
func Refunded(amount, name string) string { return amount + refundedFor + name }

// StoreText is a notification's text as a client that may not buy promotion
// reads it: no prompt to pay and no ad amount, so nothing it shows names a
// purchase. Every other text is unchanged.
func StoreText(kind, text string) string {
	switch kind {
	case "ad_review":
		return strings.TrimSuffix(text, PayToStart)
	case "ad_ended":
		if _, name, ok := strings.Cut(text, refundedFor); ok {
			return "Unspent budget was refunded for " + name
		}
	}
	return text
}
