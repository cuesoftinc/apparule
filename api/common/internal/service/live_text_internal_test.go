package service

import "testing"

func TestCommentRefusedMatchesPaymentLinksAnywhereInTheText(t *testing.T) {
	for _, body := range []string{
		"pay me at paypal.me/zainab", "send to CASH.APP/$x", "chat on wa.me/234800", "see https://t.me/room",
		"https://www.venmo.com/u/x", "go to bit.ly/abc now", "PayPal.com/PayPalMe/x", "buy.stripe.com/test",
		"wise.com/pay/me", "flutterwave.com/pay/x", "paystack.com/pay/x", "pay.link/abc",
	} {
		if !commentRefused(body) {
			t.Errorf("%q should be refused", body)
		}
	}
}

func TestCommentRefusedLetsOrdinaryTextThrough(t *testing.T) {
	for _, body := range []string{
		"love the red dress", "how much is the size 10?", "paypal me later", "that is a bit ly", "wa me", "cashapp", "t me", "paypal.com/help",
	} {
		if commentRefused(body) {
			t.Errorf("%q should be let through", body)
		}
	}
}
