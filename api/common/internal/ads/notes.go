package ads

import (
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
)

// PayToStart ends the approval notification of a campaign not paid yet. A
// client that may not buy promotion (a store build, buy_promotion false) is
// sent the sentence without it, so nothing it reads asks it to pay. It is the
// English ending; the catalog (ads.pay_prompt) holds each language's.
const PayToStart = ". Pay to start it"

// ApprovedUnpaid is the approval notification of an ad waiting for payment.
func ApprovedUnpaid(name string) string { return ApprovedUnpaidIn(i18n.Default, name) }

// ApprovedUnpaidIn is ApprovedUnpaid in lang.
func ApprovedUnpaidIn(lang, name string) string {
	return i18n.T(lang, "n.ad_approved_name", "name", name) + i18n.T(lang, "ads.pay_prompt")
}

// Refunded is the notification of an ended ad's refund: amount is the
// refunded sum as shown, name the campaign's.
func Refunded(amount, name string) string { return RefundedIn(i18n.Default, amount, name) }

// RefundedIn is Refunded in lang.
func RefundedIn(lang, amount, name string) string {
	return amount + i18n.T(lang, "ads.refunded_for") + name
}

// CreditReturned is the notification of an ended ad whose unspent budget came
// back as promotion credit: amount is that sum as shown, name the campaign's.
func CreditReturned(amount, name string) string { return CreditReturnedIn(i18n.Default, amount, name) }

// CreditReturnedIn is CreditReturned in lang.
func CreditReturnedIn(lang, amount, name string) string {
	return amount + i18n.T(lang, "ads.credit_returned_for") + name
}

// StoreText is a notification's text as a client that may not buy promotion
// reads it: no prompt to pay and no ad amount, so nothing it shows names a
// purchase. Every other text is unchanged. The text may be in any of the five
// languages: each one's pay prompt and refund wording is tried in turn.
func StoreText(kind, text string) string {
	switch kind {
	case "ad_review":
		for _, lang := range i18n.Languages {
			if trimmed := strings.TrimSuffix(text, i18n.T(lang, "ads.pay_prompt")); trimmed != text {
				return trimmed
			}
		}
	case "ad_ended":
		// A Paystack refund ends with the fee rule; the name is what precedes it.
		for _, lang := range i18n.Languages {
			text = strings.TrimSuffix(text, ". "+i18n.T(lang, "n.paystack_fee_not_refunded"))
		}
		for _, lang := range i18n.Languages {
			if _, name, ok := strings.Cut(text, i18n.T(lang, "ads.refunded_for")); ok {
				return i18n.T(lang, "n.ad_refunded_store", "name", name)
			}
		}
		for _, lang := range i18n.Languages {
			if _, name, ok := strings.Cut(text, i18n.T(lang, "ads.credit_returned_for")); ok {
				return i18n.T(lang, "n.ad_credit_store", "name", name)
			}
		}
	}
	return text
}
