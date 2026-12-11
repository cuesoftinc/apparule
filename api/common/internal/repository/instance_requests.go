package repository

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

const staffInstanceCols = `i.id, i.status, i.notes, i.instance_url, i.staff_note, i.created_at, i.updated_at,
	a.id, coalesce(a.username, ''), coalesce(a.display_name, ''), coalesce(a.email, '')`

const staffInstanceFrom = ` FROM instance_request i JOIN account a ON a.id = i.account_id`

func scanStaffInstance(r pgx.Row) (*model.StaffInstanceRequest, error) {
	var x model.StaffInstanceRequest
	err := r.Scan(&x.ID, &x.Status, &x.Notes, &x.InstanceURL, &x.StaffNote, &x.CreatedAt, &x.UpdatedAt,
		&x.Requester.AccountID, &x.Requester.Username, &x.Requester.DisplayName, &x.Requester.Email)
	return &x, err
}

// StaffInstanceRequests lists every workspace's requests for staff (run as
// system): the open ones first when status is empty, oldest first so the queue
// is worked in order; a status narrows it to that status.
func StaffInstanceRequests(ctx context.Context, tx pgx.Tx, status string, offset, limit int) ([]model.StaffInstanceRequest, error) {
	rows, err := tx.Query(ctx, `SELECT `+staffInstanceCols+staffInstanceFrom+`
		WHERE ($1 = '' OR i.status = $1)
		ORDER BY (i.status IN ('queued', 'provisioning')) DESC, i.created_at, i.id OFFSET $2 LIMIT $3`, status, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanStaffInstance)
}

// LockInstanceRequest reads one request and holds its row for the decision.
func LockInstanceRequest(ctx context.Context, tx pgx.Tx, id string) (*model.StaffInstanceRequest, error) {
	x, err := scanStaffInstance(tx.QueryRow(ctx, `SELECT `+staffInstanceCols+staffInstanceFrom+`
		WHERE i.id::text = $1 FOR UPDATE OF i`, id))
	return x, translate(err)
}

// SetInstanceRequestStatus records staff's decision on one request.
func SetInstanceRequestStatus(ctx context.Context, tx pgx.Tx, id, status, instanceURL, staffNote string) error {
	_, err := tx.Exec(ctx, `UPDATE instance_request SET status = $2, instance_url = $3, staff_note = $4, updated_at = now() WHERE id::text = $1`,
		id, status, instanceURL, staffNote)
	return err
}
