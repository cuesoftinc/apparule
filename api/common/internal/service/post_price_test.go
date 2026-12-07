package service

import (
	"errors"
	"net/http"
	"testing"
)

// A post's price carries the currency its designer named (C37): no request
// shape lets the server assume one.
func TestPostPriceNamesItsCurrency(t *testing.T) {
	price := int64(4_500_000)
	cases := []struct {
		name     string
		in       PostInput
		amount   *int64
		currency string
		refused  bool
	}{
		{name: "no price", in: PostInput{}},
		{name: "price money", in: PostInput{Price: &PriceInput{AmountMinor: 8_500, Currency: "gbp"}}, amount: int64p(8_500), currency: "GBP"},
		{name: "base price with currency", in: PostInput{BasePriceCents: &price, Currency: " eur "}, amount: &price, currency: "EUR"},
		{name: "base price alone", in: PostInput{BasePriceCents: &price}, refused: true},
		{name: "base price, unknown currency", in: PostInput{BasePriceCents: &price, Currency: "XXX"}, refused: true},
		{name: "price money wins", in: PostInput{Price: &PriceInput{AmountMinor: 100, Currency: "USD"}, BasePriceCents: &price}, amount: int64p(100), currency: "USD"},
	}
	for _, c := range cases {
		amount, code, err := postPrice(c.in)
		if c.refused {
			var e *Error
			if !errors.As(err, &e) || e.Status != http.StatusUnprocessableEntity {
				t.Errorf("%s: want 422, got %v", c.name, err)
			}
			continue
		}
		if err != nil || code != c.currency || (amount == nil) != (c.amount == nil) || (amount != nil && *amount != *c.amount) {
			t.Errorf("%s: got %v %q %v", c.name, amount, code, err)
		}
	}
}

func int64p(v int64) *int64 { return &v }
