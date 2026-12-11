package service_test

import (
	"context"
	"errors"
	"net/http"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Documented error codes that only a drive through the route proves
// (docs/engineering.md §1): each test reaches the code from the request, not
// from a stub of the check.

func TestARequestNeedsOneOfTheCallersOwnCompleteSessions(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "snap")
	in := r.in

	stranger := e.signIn(t, "uid-snap-stranger", "snap-stranger@example.com")
	ready(e, t, stranger)
	theirs, err := e.s.CreateManualSession(ctx, stranger, []service.ManualInput{{Name: "bust", ValueCM: 92}, {Name: "waist", ValueCM: 70}}, nil, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	var unfinished string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template)
			VALUES ($1, $2, 'mediapipe_2d_v2', 'processing', 'women') RETURNING id`, r.customer.WorkspaceID, r.customer.SelfCustomerID).Scan(&unfinished)
	})

	var clientsOwn string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var client string
		if err := tx.QueryRow(ctx, `INSERT INTO customer (workspace_id, kind, display_name) VALUES ($1, 'client', 'A client') RETURNING id`,
			r.customer.WorkspaceID).Scan(&client); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template)
			VALUES ($1, $2, 'mediapipe_2d_v2', 'complete', 'women') RETURNING id`, r.customer.WorkspaceID, client).Scan(&clientsOwn)
	})

	for name, id := range map[string]string{
		"a session nobody has":                     "00000000-0000-4000-8000-000000000000",
		"another customer's":                       theirs.ID,
		"a client's in the caller's own workspace": clientsOwn,
		"a scan still processing":                  unfinished,
	} {
		in.SessionID = id
		_, err := e.s.CreateRequest(ctx, r.customer, r.post, in)
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != http.StatusUnprocessableEntity || apiErr.Code != "snapshot_invalid" {
			t.Errorf("%s: %v", name, err)
		}
	}
}
