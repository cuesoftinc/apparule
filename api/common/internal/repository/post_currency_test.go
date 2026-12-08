package repository

import (
	"context"
	"errors"
	"testing"
)

// A price is written only with the currency its designer named; none is
// assumed. The check runs before the query, so no database is needed.
func TestPriceWithoutCurrencyIsRefused(t *testing.T) {
	price := int64(4_500_000)
	if _, err := InsertPost(context.Background(), nil, NewPost{DesignerID: "d", Caption: "c", BasePriceCents: &price, TurnaroundDays: 7}, nil); !errors.Is(err, ErrPriceWithoutCurrency) {
		t.Fatalf("InsertPost with a price and no currency: %v", err)
	}
	if err := InsertReel(context.Background(), nil, NewReel{DesignerID: "d", Caption: "c", BasePriceCents: &price, TurnaroundDays: 7}); !errors.Is(err, ErrPriceWithoutCurrency) {
		t.Fatalf("InsertReel with a price and no currency: %v", err)
	}
}
