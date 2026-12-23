package service

import (
	"context"
	"errors"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

func TestLabelFailureNamesWhatTheDesignerCanDo(t *testing.T) {
	ctx := context.Background()
	for _, c := range []struct {
		err  error
		code string
	}{
		{errors.New("carrier refused: insufficient wallet balance"), "label_unavailable"},
		{shipping.ErrUnavailable, "label_unavailable"},
		{shipping.ErrRateGone, "shipping_rate_gone"},
		{shipping.ErrNoRates, "no_rates"},
		{conflict("label_in_progress", "x"), "label_in_progress"},
	} {
		if got := labelFailure(ctx, "o1", "terminal", c.err); got.Code != c.code {
			t.Errorf("%v: code %s, want %s", c.err, got.Code, c.code)
		}
	}
	if got := labelFailure(ctx, "o1", "terminal", errors.New("x")); got.Message != "We can't book delivery right now. We've been told and will sort it out; please try again later." {
		t.Errorf("message: %s", got.Message)
	}
}
