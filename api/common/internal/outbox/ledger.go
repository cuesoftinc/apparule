package outbox

import (
	"context"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

// unsettledLimit bounds one look at the published rows no settle has confirmed.
const unsettledLimit = 1000

// Ledger reads and records, in the outbox, which published rows a settle of
// their consumer has covered. It survives common scaling to zero.
type Ledger struct {
	DB *repository.DB
}

var _ wake.Ledger = Ledger{}

// Unsettled lists the published rows at least minAge old that no confirmed settle has covered.
func (l Ledger) Unsettled(ctx context.Context, minAge time.Duration) ([]wake.Row, error) {
	var out []wake.Row
	rows, err := l.DB.UnsettledRowsOnce(ctx, minAge, unsettledLimit)
	for _, r := range rows {
		out = append(out, wake.Row{ID: r.ID, Event: r.Event, Age: r.Age})
	}
	return out, err
}

// Settled records that a settle answered after the rows were published.
func (l Ledger) Settled(ctx context.Context, ids []int64) error {
	if len(ids) == 0 {
		return nil
	}
	return l.DB.MarkSettledOnce(ctx, ids)
}
