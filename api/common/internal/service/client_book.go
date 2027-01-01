package service

import (
	"context"
	"errors"
	"net/http"
	"sort"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// ── The tailor client book (R21, R5, R38) ───────────────────────────────
//
// A client is a customer row of kind client in the designer's own workspace:
// the workspace policy and the workspace filter of every query keep a book to
// its designer. A client who shares their Apparule measurements is linked by
// a client_share row; the designer reads the client's newest saved sessions
// through that active share and through nothing else, so a revoked share
// stops the reads at once.

const clientBookLimit = 500

// The notification kinds of a measurement share: both open Measurement Sharing.
const (
	kindShareRequest = "measurement_share_request"
	kindShareRevoked = "measurement_share_revoked"
	// kindClientConsent tells a designer a shop customer answered their consent link.
	kindClientConsent = "client_consent"
)

// ClientInput is the body of POST /designer/clients.
type ClientInput struct {
	Name     string  `json:"name"`
	Contact  string  `json:"contact"`
	Notes    string  `json:"notes"`
	Template *string `json:"template"`
}

// ClientPatchInput is the body of PATCH /designer/clients/{id}; absent fields stay.
type ClientPatchInput struct {
	Name     *string `json:"name"`
	Contact  *string `json:"contact"`
	Notes    *string `json:"notes"`
	Template *string `json:"template"`
}

// ClientSessionInput is the body of POST /designer/clients/{id}/sessions: tape
// values typed by hand, or the height (and optional weight) of a two-photo
// capture taken on the client's behalf.
type ClientSessionInput struct {
	Method        string        `json:"method"`
	InputHeightCM *float64      `json:"input_height_cm"`
	InputWeightKG *float64      `json:"input_weight_kg"`
	Measurements  []ManualInput `json:"measurements"`
}

func validTemplate(t *string) error {
	if t != nil && *t != "women" && *t != "men" {
		return invalid("Template must be women or men")
	}
	return nil
}

func validClientText(name, contact, notes *string) error {
	if name != nil {
		n := utf8.RuneCountInString(strings.TrimSpace(*name))
		if n < 1 || n > 80 {
			return invalid("A client needs a name of up to 80 characters")
		}
	}
	if contact != nil && utf8.RuneCountInString(strings.TrimSpace(*contact)) > 80 {
		return invalid("Contact is up to 80 characters")
	}
	if notes != nil && utf8.RuneCountInString(*notes) > 2000 {
		return invalid("Notes are up to 2000 characters")
	}
	return nil
}

func bookDesigner(p *Principal) error {
	if _, err := requireDesigner(p, "Enable a designer profile to keep a client book"); err != nil {
		return err
	}
	return active(p)
}

// effectiveMeasurements is a session's value for each measure: a correction
// appended after the pipeline's value replaces it, in first-seen order.
func effectiveMeasurements(ms []model.Measurement) []model.Measurement {
	out := make([]model.Measurement, 0, len(ms))
	at := map[string]int{}
	for _, m := range ms {
		if i, ok := at[m.Name]; ok {
			out[i] = m
			continue
		}
		at[m.Name] = len(out)
		out = append(out, m)
	}
	return out
}

// latestOf is the newest value of each measure across sessions, newest first.
func latestOf(sessions []model.ClientSession) []model.Measurement {
	out := []model.Measurement{}
	at := map[string]int{}
	for _, s := range sessions {
		for _, m := range s.Measurements {
			i, seen := at[m.Name]
			switch {
			case !seen:
				at[m.Name] = len(out)
				out = append(out, m)
			case out[i].LessCertain && !m.LessCertain:
				out[i] = m
			}
		}
	}
	return out
}

func clientSession(r *repository.SessionRow, source string) model.ClientSession {
	out := model.ClientSession{ID: r.ID, Source: source, Method: r.Method, Status: r.Status, InputHeightCM: r.InputHeightCM,
		Measurements: effectiveMeasurements(readMeasurements(r)), CreatedAt: r.CreatedAt}
	out.InputWeightKG = r.InputWeightKG
	out.WeightMissing = weightMissing(r)
	return out
}

// ListClients is GET /designer/clients: the caller's book, searched by name or
// contact and sorted by name, last measured, most orders or newest added.
func (s *Services) ListClients(ctx context.Context, p *Principal, query, order string, pg Paging) (any, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	switch order {
	case "", "name", "measured", "orders", "added":
	default:
		return nil, invalid("sort must be name, measured, orders or added")
	}
	var list []model.Client
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		rows, err := repository.ListClients(ctx, tx, p.WorkspaceID, query, clientBookLimit)
		if err != nil {
			return err
		}
		list, err = s.withStats(ctx, tx, p, rows)
		return err
	})
	if err != nil {
		return nil, err
	}
	sortClients(list, order)
	if pg.Offset >= len(list) {
		list = nil
	} else {
		list = list[pg.Offset:min(len(list), pg.Offset+pg.Limit+1)]
	}
	return page(list, pg), nil
}

// withStats adds the shared sessions and the orders of each linked client to
// the counts of the entry's own sessions.
func (s *Services) withStats(ctx context.Context, tx pgx.Tx, p *Principal, rows []*repository.ClientRow) ([]model.Client, error) {
	var linked []string
	for _, r := range rows {
		if r.LinkedAccountID != "" {
			linked = append(linked, r.LinkedAccountID)
		}
	}
	var shared map[string]model.Client
	if err := repository.Bypass(ctx, tx, func() (err error) {
		shared, err = repository.SharedStats(ctx, tx, linked)
		return err
	}); err != nil {
		return nil, err
	}
	orders, err := repository.OrderCounts(ctx, tx, p.AccountID, linked)
	if err != nil {
		return nil, err
	}
	ids := make([]string, len(rows))
	for i, r := range rows {
		ids[i] = r.ID
	}
	consents := map[string]*model.ClientConsent{}
	if err := s.attachConsents(ctx, tx, ids, func(id string, c *model.ClientConsent) { consents[id] = c }); err != nil {
		return nil, err
	}
	out := make([]model.Client, len(rows))
	for i, r := range rows {
		c := r.Client
		c.Consent = consents[r.ID]
		if r.LinkedAccountID != "" {
			st := shared[r.LinkedAccountID]
			c.SessionCount += st.SessionCount
			if st.MeasuredAt != nil && (c.MeasuredAt == nil || st.MeasuredAt.After(*c.MeasuredAt)) {
				c.MeasuredAt = st.MeasuredAt
			}
			c.OrderCount = orders[r.LinkedAccountID]
		}
		out[i] = c
	}
	return out, nil
}

func sortClients(list []model.Client, order string) {
	less := func(i, j int) bool { return strings.ToLower(list[i].Name) < strings.ToLower(list[j].Name) }
	switch order {
	case "measured":
		less = func(i, j int) bool {
			a, b := list[i].MeasuredAt, list[j].MeasuredAt
			switch {
			case a == nil && b == nil:
				return strings.ToLower(list[i].Name) < strings.ToLower(list[j].Name)
			case a == nil:
				return false
			case b == nil:
				return true
			}
			return a.After(*b)
		}
	case "orders":
		less = func(i, j int) bool {
			if list[i].OrderCount != list[j].OrderCount {
				return list[i].OrderCount > list[j].OrderCount
			}
			return strings.ToLower(list[i].Name) < strings.ToLower(list[j].Name)
		}
	case "added":
		less = func(i, j int) bool { return list[i].CreatedAt.After(list[j].CreatedAt) }
	}
	sort.SliceStable(list, less)
}

// CreateClient is POST /designer/clients.
func (s *Services) CreateClient(ctx context.Context, p *Principal, in ClientInput) (*model.ClientDetail, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	name := strings.TrimSpace(in.Name)
	if err := validClientText(&name, &in.Contact, &in.Notes); err != nil {
		return nil, err
	}
	if err := validTemplate(in.Template); err != nil {
		return nil, err
	}
	var id string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM customer WHERE workspace_id = $1 AND kind = 'client' AND deleted_at IS NULL`, p.WorkspaceID).Scan(&n); err != nil {
			return err
		}
		if n >= clientBookLimit {
			return conflict("client_book_full", "A client book holds up to 500 clients")
		}
		var err error
		id, err = repository.InsertClient(ctx, tx, p.WorkspaceID, name, strings.TrimSpace(in.Contact), in.Notes, in.Template)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.Client(ctx, p, id)
}

// Client is GET /designer/clients/{id}.
func (s *Services) Client(ctx context.Context, p *Principal, id string) (*model.ClientDetail, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	var out model.ClientDetail
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetClient(ctx, tx, p.WorkspaceID, id)
		if err != nil {
			return err
		}
		own, err := repository.ListSessions(ctx, tx, id, 0, 200)
		if err != nil {
			return err
		}
		var shared []*repository.SessionRow
		if row.LinkedAccountID != "" {
			if err := repository.Bypass(ctx, tx, func() error {
				var err error
				shared, err = repository.SharedSessions(ctx, tx, row.LinkedAccountID)
				return err
			}); err != nil {
				return err
			}
		}
		out.Sessions = []model.ClientSession{}
		for _, r := range own {
			out.Sessions = append(out.Sessions, clientSession(r, "tailor"))
		}
		for _, r := range shared {
			out.Sessions = append(out.Sessions, clientSession(r, "shared"))
		}
		sort.SliceStable(out.Sessions, func(i, j int) bool { return out.Sessions[i].CreatedAt.After(out.Sessions[j].CreatedAt) })
		out.Latest = latestOf(out.Sessions)
		out.Orders = []model.ClientOrder{}
		if row.LinkedAccountID != "" {
			if out.Orders, err = repository.ClientOrders(ctx, tx, p.AccountID, row.LinkedAccountID); err != nil {
				return err
			}
		}
		out.Client = row.Client
		if err := s.attachConsents(ctx, tx, []string{id}, func(_ string, c *model.ClientConsent) { out.Consent = c }); err != nil {
			return err
		}
		// An agreement under staff review shows nothing of what it covers.
		if out.Consent != nil && out.Consent.State == "suspended" {
			out.Sessions, out.Latest = []model.ClientSession{}, []model.Measurement{}
		}
		out.SessionCount = len(out.Sessions)
		if len(out.Sessions) > 0 {
			t := out.Sessions[0].CreatedAt
			out.MeasuredAt = &t
		}
		out.OrderCount = len(out.Orders)
		return nil
	})
	if err != nil {
		return nil, err
	}
	return &out, nil
}

// UpdateClient is PATCH /designer/clients/{id}.
func (s *Services) UpdateClient(ctx context.Context, p *Principal, id string, in ClientPatchInput) (*model.ClientDetail, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	if in.Name != nil {
		t := strings.TrimSpace(*in.Name)
		in.Name = &t
	}
	if in.Contact != nil {
		t := strings.TrimSpace(*in.Contact)
		in.Contact = &t
	}
	if err := validClientText(in.Name, in.Contact, in.Notes); err != nil {
		return nil, err
	}
	if err := validTemplate(in.Template); err != nil {
		return nil, err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		before, err := repository.GetClient(ctx, tx, p.WorkspaceID, id)
		if err != nil {
			return err
		}
		if err := repository.UpdateClient(ctx, tx, p.WorkspaceID, id, repository.ClientPatch{Name: in.Name, Contact: in.Contact, Notes: in.Notes, Template: in.Template}); err != nil {
			return err
		}
		// Links sent to the old contact must not keep showing the measurements to whoever holds it now.
		if in.Contact != nil && *in.Contact != before.Contact {
			return repository.Bypass(ctx, tx, func() error {
				if err := repository.RevokeClientCopies(ctx, tx, id, s.Now()); err != nil {
					return err
				}
				// A consent link that nobody answered went to the old contact too.
				if err := repository.LockClientConsentCustomer(ctx, tx, id); err != nil {
					return err
				}
				return repository.CancelClientConsents(ctx, tx, id, s.Now())
			})
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.Client(ctx, p, id)
}

// DeleteClient is DELETE /designer/clients/{id}: the entry, its sessions and
// their photos. A client's own account and measurements are untouched.
func (s *Services) DeleteClient(ctx context.Context, p *Principal, id string) error {
	if err := bookDesigner(p); err != nil {
		return err
	}
	var keys []string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetClient(ctx, tx, p.WorkspaceID, id); err != nil {
			return err
		}
		var err error
		if keys, err = repository.ClientCaptureKeys(ctx, tx, id); err != nil {
			return err
		}
		trainKeys, err := s.dropTraining(ctx, tx, func() ([]string, error) {
			return repository.DeleteTrainingForCustomer(ctx, tx, id)
		})
		if err != nil {
			return err
		}
		keys = append(keys, trainKeys...)
		return repository.DeleteClient(ctx, tx, p.WorkspaceID, id)
	})
	if err != nil {
		return err
	}
	for _, k := range keys {
		_ = s.Store.Delete(ctx, k)
	}
	return nil
}

// checkClient proves the entry is in the caller's book before a session is made for it.
func (s *Services) checkClient(ctx context.Context, p *Principal, id string) error {
	if err := bookDesigner(p); err != nil {
		return err
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetClient(ctx, tx, p.WorkspaceID, id); err != nil {
			return err
		}
		// A client who was asked for consent is measured only once they agreed (#406): the ticket checks it.
		_, err := s.requireClientConsent(ctx, tx, id)
		return err
	})
}

// CreateClientManual stores tape values for a client (typed by hand).
func (s *Services) CreateClientManual(ctx context.Context, p *Principal, clientID string, ms []ManualInput, heightCM, weightKG *float64, key string) (*model.Session, error) {
	if err := s.checkClient(ctx, p, clientID); err != nil {
		return nil, err
	}
	return s.createManual(ctx, p, clientID, ms, heightCM, weightKG, key)
}

// CreateClientCapture starts the two-photo capture on a client's behalf, with
// the height and the optional weight (R38).
func (s *Services) CreateClientCapture(ctx context.Context, p *Principal, clientID string, heightCM float64, weightKG *float64, key string) (*model.CaptureStarted, error) {
	if err := s.checkClient(ctx, p, clientID); err != nil {
		return nil, err
	}
	return s.createCapture(ctx, p, clientID, heightCM, weightKG, key)
}

// ── Shares ──────────────────────────────────────────────────────────────

// RequestShare is POST /designer/clients/{id}/share: the designer asks the
// owner of an Apparule account to share their measurements. Nothing is read
// until the client agrees.
func (s *Services) RequestShare(ctx context.Context, p *Principal, clientID, username string) (*model.ClientDetail, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	username = strings.TrimPrefix(strings.ToLower(strings.TrimSpace(username)), "@")
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID); err != nil {
			return err
		}
		target, err := repository.AccountByUsername(ctx, tx, username)
		if errors.Is(err, repository.ErrNotFound) {
			return invalid("No Apparule account has that username")
		}
		if err != nil {
			return err
		}
		band, consent, err := repository.ShareTargetState(ctx, tx, target)
		if err != nil {
			return err
		}
		// A teen whose parent declined reads as no account at all.
		if target == p.AccountID || band == "" || (band == repository.AgeBand13to17 && consent == repository.ParentConsentDeclined) {
			return invalid("No Apparule account has that username")
		}
		if cur, err := repository.ShareByCustomer(ctx, tx, clientID); err == nil {
			if cur.Status == "active" || cur.Status == "pending" {
				return conflict("already_linked", "This client is already linked to an Apparule account")
			}
			if err := repository.DeleteShare(ctx, tx, cur.ID); err != nil {
				return err
			}
		} else if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		if _, err := repository.ShareByPair(ctx, tx, p.AccountID, target); err == nil {
			return conflict("already_linked", "That account is already linked to another client in your book")
		} else if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		if err := repository.InsertShare(ctx, tx, clientID, p.AccountID, target, "pending", "designer"); err != nil {
			return err
		}
		if band == repository.AgeBand13to17 && consent != repository.ParentConsentApproved {
			// R51: held for the parent; the teen is told once it approves.
			return nil
		}
		return notify(ctx, tx, note{To: target, Kind: kindShareRequest, PayloadRef: p.Username, RefKind: "account",
			Msg: say("n.share_request", "user", p.Username), Actor: s.actor(ctx, tx, p)})
	})
	if err != nil {
		return nil, err
	}
	return s.Client(ctx, p, clientID)
}

// StopShare is DELETE /designer/clients/{id}/share: the designer ends or
// withdraws the link. The entry stays; the client's measurements stop showing.
func (s *Services) StopShare(ctx context.Context, p *Principal, clientID string) (*model.ClientDetail, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID); err != nil {
			return err
		}
		sh, err := repository.ShareByCustomer(ctx, tx, clientID)
		if err != nil {
			return err
		}
		if sh.Status == "active" || sh.Status == "pending" {
			if err := repository.SetShareStatus(ctx, tx, sh.ID, "revoked"); err != nil {
				return err
			}
		}
		if sh.Status != "active" {
			return nil
		}
		return notify(ctx, tx, note{To: sh.ClientAccount, Kind: kindShareRevoked, PayloadRef: p.Username, RefKind: "account",
			Msg: say("n.share_revoked", "user", p.Username), Actor: s.actor(ctx, tx, p)})
	})
	if err != nil {
		return nil, err
	}
	return s.Client(ctx, p, clientID)
}

func minorSharing() error {
	return newErr(http.StatusForbidden, "minor_cannot_share", "Answer the age question before sharing measurements with a designer")
}

// canShare lets an adult share, and a 13 to 17 account once its parent has
// approved it (R51): a held teen is refused with parent_consent_pending, and
// an account that has not answered the age question is held to that rule.
func canShare(p *Principal) error {
	if err := AwaitingParent(p); err != nil {
		return err
	}
	if p.AgeBand == "" {
		return minorSharing()
	}
	return nil
}

// MyShares is GET /me/measurement-shares: the designers the caller has been
// asked by, shares with or has stopped sharing with.
func (s *Services) MyShares(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.MeasurementShare
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		list, err = repository.ClientShares(ctx, tx, p.AccountID)
		return err
	})
	list = list[min(pg.Offset, len(list)):]
	return page(list[:min(len(list), pg.Limit+1)], pg), err
}

func (s *Services) myShare(ctx context.Context, p *Principal, id string) (*model.MeasurementShare, error) {
	var out *model.MeasurementShare
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		all, err := repository.ClientShares(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		for i := range all {
			if all[i].ID == id {
				out = &all[i]
			}
		}
		return nil
	})
	if err == nil && out == nil {
		err = ErrNotFound
	}
	return out, err
}

// ShareWith is POST /me/measurement-shares: the caller agrees to let a
// designer read their saved measurements, which puts them in the designer's
// book (or turns a pending request into an active share).
func (s *Services) ShareWith(ctx context.Context, p *Principal, designerUsername string) (*model.MeasurementShare, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := canShare(p); err != nil {
		return nil, err
	}
	designerUsername = strings.TrimPrefix(strings.ToLower(strings.TrimSpace(designerUsername)), "@")
	var shareID string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		designer, err := repository.AccountByUsername(ctx, tx, designerUsername)
		if errors.Is(err, repository.ErrNotFound) {
			return invalid("No designer has that username")
		}
		if err != nil {
			return err
		}
		if designer == p.AccountID {
			return invalid("You cannot share with yourself")
		}
		return repository.Bypass(ctx, tx, func() error {
			workspace, err := repository.DesignerWorkspace(ctx, tx, designer)
			if errors.Is(err, repository.ErrNotFound) {
				return invalid("No designer has that username")
			}
			if err != nil {
				return err
			}
			cur, err := repository.ShareByPair(ctx, tx, designer, p.AccountID)
			switch {
			case err == nil:
				shareID = cur.ID
				if cur.Status != "active" {
					return repository.SetShareStatus(ctx, tx, cur.ID, "active")
				}
				return nil
			case !errors.Is(err, repository.ErrNotFound):
				return err
			}
			_, display, err := repository.AccountNames(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if display == "" {
				display = p.Username
			}
			customer, err := repository.InsertSharedClient(ctx, tx, workspace, p.AccountID, display)
			if err != nil {
				return err
			}
			if err := repository.InsertShare(ctx, tx, customer, designer, p.AccountID, "active", "client"); err != nil {
				return err
			}
			sh, err := repository.ShareByCustomer(ctx, tx, customer)
			shareID = sh.ID
			return err
		})
	})
	if err != nil {
		return nil, err
	}
	return s.myShare(ctx, p, shareID)
}

// AcceptShare is POST /me/measurement-shares/{id}/accept: the client agrees to
// a designer's request.
func (s *Services) AcceptShare(ctx context.Context, p *Principal, id string) (*model.MeasurementShare, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := canShare(p); err != nil {
		return nil, err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		sh, err := repository.ShareByID(ctx, tx, id)
		if err != nil {
			return err
		}
		if sh.ClientAccount != p.AccountID {
			return ErrNotFound
		}
		if sh.Status == "active" {
			return nil
		}
		if sh.Status != "pending" {
			return conflict("invalid_transition", "That request is no longer open")
		}
		return repository.SetShareStatus(ctx, tx, id, "active")
	})
	if err != nil {
		return nil, err
	}
	return s.myShare(ctx, p, id)
}

// RevokeShare is DELETE /me/measurement-shares/{id}: the client declines a
// request or stops sharing. The designer's reads end at once.
func (s *Services) RevokeShare(ctx context.Context, p *Principal, id string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		sh, err := repository.ShareByID(ctx, tx, id)
		if err != nil {
			return err
		}
		if sh.ClientAccount != p.AccountID {
			return ErrNotFound
		}
		switch sh.Status {
		case "pending":
			return repository.SetShareStatus(ctx, tx, id, "declined")
		case "active":
			return repository.SetShareStatus(ctx, tx, id, "revoked")
		}
		return nil
	})
}
