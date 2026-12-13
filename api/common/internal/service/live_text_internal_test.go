package service

import "testing"

func TestCommentRefusedMatchesPaymentLinksAnywhereInTheText(t *testing.T) {
	for _, body := range []string{
		"pay me at paypal.me/zainab", "send to CASH.APP/$x", "chat on wa.me/234800", "see https://t.me/room",
		"https://www.venmo.com/u/x", "go to bit.ly/abc now", "PayPal.com/PayPalMe/x", "buy.stripe.com/test",
		"wise.com/pay/me", "flutterwave.com/pay/x", "paystack.com/pay/x", "pay.link/abc", "https://pay.venmo.com/x", "me@wa.me",
	} {
		if !commentRefused(body) {
			t.Errorf("%q should be refused", body)
		}
	}
}

func TestCommentRefusedSeesThroughWhatReadersTakeForAnAddress(t *testing.T) {
	for name, body := range map[string]string{
		"full-width host":           "pay me at ｐａｙｐａｌ．ｍｅ/zainab",
		"full-width letters":        "ＣＡＳＨ.ＡＰＰ/$x",
		"zero-width joined host":    "pay me at pay‍pal.me/zainab",
		"zero-width space in label": "chat on w​a.me/234800",
		"soft hyphen":               "bit­.ly/abc",
		"ideographic full stop":     "pay me at paypal。me/zainab",
		"half-width full stop":      "venmo｡com/u/x",
		"one dot lookalike":         "send to cash․app/$x",
		"full-width scheme":         "ｈｔｔｐｓ：//t.me/room",
	} {
		if !commentRefused(body) {
			t.Errorf("%s: %q should be refused", name, body)
		}
	}
}

func TestCommentRefusedFindsAHostThatIsNotTheFirstPartOfALink(t *testing.T) {
	for name, body := range map[string]string{
		"host in a query":           "evil.com/x?u=paystack.com/pay",
		"host in a fragment":        "evil.com/x#paystack.com/pay/me",
		"host after userinfo":       "http://evil.com\\@paystack.com/pay",
		"host after a backslash":    "evil.com\\paystack.com/pay",
		"trailing dot":              "paystack.com./pay/me",
		"trailing dot on a bare":    "pay me on wa.me.",
		"scheme confusion":          "paystack.com/pay://x",
		"host as the scheme":        "paypal.me://x",
		"text before the scheme":    "cash.app+https://evil.com",
		"subdomain":                 "https://pay.cash.app/x",
		"host after a mixed prefix": "ＥＶＩＬ。com/x?u=ｐａｙｓｔａｃｋ．com/pay",
	} {
		if !commentRefused(body) {
			t.Errorf("%s: %q should be refused", name, body)
		}
	}
}

func TestCommentRefusedLetsOrdinaryTextThrough(t *testing.T) {
	for _, body := range []string{
		"love the red dress", "how much is the size 10?", "paypal me later", "that is a bit ly", "wa me", "cashapp", "t me", "paypal.com/help",
		"see example.com/dress", "pay‍ me later",
	} {
		if commentRefused(body) {
			t.Errorf("%q should be let through", body)
		}
	}
}
