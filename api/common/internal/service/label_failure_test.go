package service

import (
	"context"
	"errors"
	"fmt"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

func TestLabelFailureNamesWhatTheDesignerCanDo(t *testing.T) {
	ctx := context.Background()
	for _, c := range []struct {
		err  error
		code string
	}{
		{fmt.Errorf("%w: refused", shipping.ErrUnavailable), "label_unavailable"},
		{errors.New("database is down"), "shipping_unavailable"},
		{shipping.ErrUnavailable, "label_unavailable"},
		{shipping.ErrRateGone, "shipping_rate_gone"},
		{shipping.ErrNoRates, "no_rates"},
		{conflict("label_in_progress", "x"), "label_in_progress"},
	} {
		if got := labelFailure(ctx, "o1", "terminal", c.err); got.Code != c.code {
			t.Errorf("%v: code %s, want %s", c.err, got.Code, c.code)
		}
	}
	if got := labelFailure(ctx, "o1", "terminal", shipping.ErrUnavailable); got.Message != "We can't book delivery right now. We've been told and will sort it out; please try again later." {
		t.Errorf("message: %s", got.Message)
	}
}
