package service

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// instanceStatusMoves is what staff may do to a request in each status: a
// queued request starts provisioning or is turned away, a provisioning one
// goes active or is turned away, an active one is deprovisioned, and the other
// statuses are final. cancelled is the requester withdrawing; staff may record
// it on a requester's behalf.
var instanceStatusMoves = map[string][]string{
	"queued":       {"provisioning", "rejected", "cancelled"},
	"provisioning": {"active", "rejected", "cancelled"},
	"active":       {"deprovisioned"},
}

var instanceStatuses = map[string]bool{"queued": true, "provisioning": true, "active": true, "rejected": true, "cancelled": true, "deprovisioned": true}

// kindInstanceRequest is the notification a status change sends the requester;
// its payload is the request id.
const kindInstanceRequest = "instance_request"

// StaffInstanceRequests is GET /moderation/instance-requests?status=: the queue
// across every workspace, open requests first.
func (s *Services) StaffInstanceRequests(ctx context.Context, p *Principal, status string, pg Paging) (any, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if status != "" && !instanceStatuses[status] {
		return nil, invalid("status is queued, provisioning, active, rejected, cancelled or deprovisioned")
	}
	var list []model.StaffInstanceRequest
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		list, err = repository.StaffInstanceRequests(ctx, tx, status, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// InstanceStatusInput is the body of POST /moderation/instance-requests/{id}/status.
type InstanceStatusInput struct {
	Status      string `json:"status"`
	InstanceURL string `json:"instance_url"`
	Note        string `json:"note"`
}

// SetInstanceRequestStatus is POST /moderation/instance-requests/{id}/status:
// staff move a request along the status enum; the requester gets one
// notification, mirrored by email, in the same transaction. An active request
// carries the instance address, a rejection says why.
func (s *Services) SetInstanceRequestStatus(ctx context.Context, p *Principal, id string, in InstanceStatusInput) (*model.StaffInstanceRequest, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !instanceStatuses[in.Status] || in.Status == "queued" {
		return nil, invalid("status is provisioning, active, rejected, cancelled or deprovisioned")
	}
	why, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	address, err := webURL(in.InstanceURL, "Instance address")
	if err != nil {
		return nil, err
	}
	if in.Status == "active" && address == "" {
		return nil, invalid("Add the instance address")
	}
	if in.Status == "rejected" && why == "" {
		return nil, invalid("Say why the request was turned down")
	}
	var out *model.StaffInstanceRequest
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		cur, err := repository.LockInstanceRequest(ctx, tx, id)
		if errors.Is(err, repository.ErrNotFound) {
			return ErrNotFound
		}
		if err != nil {
			return err
		}
		if !allowedInstanceMove(cur.Status, in.Status) {
			return conflict("invalid_transition", "Cannot move an instance request from "+cur.Status+" to "+in.Status)
		}
		// An address stays on the request once set, so a deprovisioned one still shows what it was.
		if address == "" {
			address = cur.InstanceURL
		}
		if err := repository.SetInstanceRequestStatus(ctx, tx, id, in.Status, address, why); err != nil {
			return err
		}
		if err := notify(ctx, tx, instanceNote(cur.Requester.AccountID, id, in.Status, address, why)); err != nil {
			return err
		}
		out, err = repository.LockInstanceRequest(ctx, tx, id)
		return err
	})
	return out, err
}

func allowedInstanceMove(from, to string) bool {
	for _, next := range instanceStatusMoves[from] {
		if next == to {
			return true
		}
	}
	return false
}

// instanceNoticeText is the line the requester reads for a status.
func instanceNoticeText(status, address, why string) string {
	switch status {
	case "provisioning":
		return "Your cloud instance is being set up"
	case "active":
		return "Your cloud instance is ready at " + address
	case "rejected":
		return "Your cloud instance request was not approved: " + why
	case "cancelled":
		return "Your cloud instance request was cancelled"
	default:
		return "Your cloud instance was shut down"
	}
}

func instanceNote(to, id, status, address, why string) note {
	return note{To: to, Kind: kindInstanceRequest, PayloadRef: id, RefKind: "instance_request",
		Text: instanceNoticeText(status, address, why), Email: true}
}
