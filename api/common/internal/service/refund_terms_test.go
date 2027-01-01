package service

import (
	"context"
	"testing"
	"time"
)

func TestTheTermsAnOrderWasPaidUnder(t *testing.T) {
	from := time.Date(2027, 1, 24, 23, 0, 0, 0, time.UTC)
	at := func(d time.Duration) *time.Time { v := from.Add(d); return &v }
	for name, c := range map[string]struct {
		paid, booked *time.Time
		want         RefundTerms
	}{
		"paid a second before":                     {at(-time.Second), at(-time.Second), RefundTermsBefore},
		"paid on the moment":                       {at(0), at(time.Second), RefundTermsFrom},
		"paid before, webhook late":                {at(-time.Minute), at(5 * time.Minute), RefundTermsBefore},
		"no paid time, booked a second before":     {nil, at(-time.Second), RefundTermsBefore},
		"no paid time, booked on the moment":       {nil, at(0), RefundTermsUnknown},
		"nothing known":                            {nil, nil, RefundTermsUnknown},
		"provider's clock ahead, booked before it": {at(time.Minute), at(-time.Minute), RefundTermsBefore},
	} {
		if got := refundTermsOf(from, c.paid, c.booked); got != c.want {
			t.Errorf("%s: %d, want %d", name, got, c.want)
		}
	}
}

func TestAPaidTimeThatCannotBeTrustedIsLeftEmpty(t *testing.T) {
	now := time.Date(2027, 1, 25, 9, 0, 0, 0, time.UTC)
	text := func(s string) *string { return &s }
	for name, raw := range map[string]*string{"missing": nil, "empty": text(""), "no time": text("yesterday"), "in the future": text("2027-01-25T09:06:00Z")} {
		if got := providerPaidAt(context.Background(), raw, now); got != nil {
			t.Errorf("%s: %v", name, got)
		}
	}
	if got := providerPaidAt(context.Background(), text("2027-01-25T10:02:00.5+01:00"), now); got == nil || !got.Equal(time.Date(2027, 1, 25, 9, 2, 0, 5e8, time.UTC)) {
		t.Errorf("a readable time within the clocks' difference is kept: %v", got)
	}
}
