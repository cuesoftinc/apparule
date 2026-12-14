package service

import (
	"context"
	"encoding/csv"
	"fmt"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const maxOrderLines = 40

var sizeLabel = regexp.MustCompile(`^[\p{L}\p{N} ./+-]{1,20}$`)

// requireVerifiedBuyer holds the buyer role and the staff check: orders and samples open only after it.
func requireVerifiedBuyer(ctx context.Context, tx pgx.Tx, p *Principal) error {
	if err := requireBuyer(ctx, tx, p); err != nil {
		return err
	}
	status, err := repository.BuyerStatus(ctx, tx, p.AccountID)
	if err != nil {
		return err
	}
	if status != "verified" {
		return forbiddenReason("buyer_unverified", "Orders and samples open once staff verify your buyer account", nil)
	}
	return nil
}

func belowMinimum(message string, details map[string]any) *Error {
	details["reason"] = "below_minimum"
	return &Error{Status: http.StatusUnprocessableEntity, Code: "below_minimum", Message: message, Details: details}
}

func orderState(message string) *Error { return conflict("order_state", message) }

// ── Orders ──────────────────────────────────────────────────────────────

// OrderLineInput is one size of one look.
type OrderLineInput struct {
	PostID    string `json:"post_id"`
	SizeLabel string `json:"size_label"`
	Quantity  int    `json:"quantity"`
}

// OrderInput is the body of POST /designers/{username}/wholesale-orders.
type OrderInput struct {
	InquiryID string           `json:"inquiry_id"`
	Note      string           `json:"note"`
	Lines     []OrderLineInput `json:"lines"`
}

func cleanSize(s string) (string, error) {
	s = strings.TrimSpace(s)
	if !sizeLabel.MatchString(s) {
		return "", invalid("size_label must be 1-20 letters, numbers or spaces")
	}
	return s, nil
}

func (in OrderInput) lines() ([]OrderLineInput, error) {
	if len(in.Lines) < 1 || len(in.Lines) > maxOrderLines {
		return nil, invalid("An order needs 1-40 lines")
	}
	type key struct{ post, size string }
	at := map[key]int{}
	var out []OrderLineInput
	for _, l := range in.Lines {
		if !validUUID(l.PostID) {
			return nil, invalid("post_id must be a look")
		}
		size, err := cleanSize(l.SizeLabel)
		if err != nil {
			return nil, err
		}
		if l.Quantity < 1 || l.Quantity > maxQuoteUnits {
			return nil, invalid("quantity must be 1-100000")
		}
		k := key{l.PostID, size}
		if i, ok := at[k]; ok {
			out[i].Quantity += l.Quantity
			continue
		}
		at[k] = len(out)
		out = append(out, OrderLineInput{PostID: l.PostID, SizeLabel: size, Quantity: l.Quantity})
	}
	return out, nil
}

func (s *Services) signWholesaleOrder(ctx context.Context, o *model.WholesaleOrder) *model.WholesaleOrder {
	for i := range o.Lines {
		o.Lines[i].ImageURL = s.thumb(ctx, o.Lines[i].ImageKey)
	}
	return o
}

func (s *Services) wholesaleOrderOut(ctx context.Context, tx pgx.Tx, p *Principal, row *repository.WholesaleOrderRow) (*model.WholesaleOrder, error) {
	out := row.WholesaleOrder
	out.As = "buyer"
	if row.DesignerAccount == p.AccountID {
		out.As = "designer"
	}
	buyer, err := repository.AccountPerson(ctx, tx, row.BuyerID)
	if err != nil {
		return nil, err
	}
	designer, err := repository.AccountPerson(ctx, tx, row.DesignerAccount)
	if err != nil {
		return nil, err
	}
	out.Buyer, out.Designer = *buyer, *designer
	for _, l := range out.Lines {
		out.TotalUnits += l.Quantity
		price := l.UnitPriceMinor
		if l.AcceptedUnitPriceMinor != nil {
			price = *l.AcceptedUnitPriceMinor
		}
		out.TotalMinor += price * int64(l.Quantity)
	}
	return &out, nil
}

// CreateWholesaleOrder is POST /designers/{username}/wholesale-orders: a verified buyer asks for a size run at the designer's wholesale prices.
func (s *Services) CreateWholesaleOrder(ctx context.Context, p *Principal, username string, in OrderInput) (*model.WholesaleOrder, error) {
	if err := s.refuseReviewSignUp(p, reviewSignUpBuy); err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	lines, err := in.lines()
	if err != nil {
		return nil, err
	}
	note, err := tidy(in.Note, 1000, "Note")
	if err != nil {
		return nil, err
	}
	if hasControl(in.Note, true) {
		return nil, invalid("Note can't hold control characters")
	}
	var inquiry *string
	if in.InquiryID != "" {
		if !validUUID(in.InquiryID) {
			return nil, invalid("inquiry_id must be an inquiry of yours with this designer")
		}
		inquiry = &in.InquiryID
	}
	var out *model.WholesaleOrder
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireVerifiedBuyer(ctx, tx, p); err != nil {
			return err
		}
		d, err := repository.DesignerByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		if d.AccountID == p.AccountID {
			return invalid("You can't order from yourself")
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
			return err
		}
		terms, err := repository.WholesaleOf(ctx, tx, d.ID)
		if err != nil {
			return err
		}
		if !terms.Enabled {
			return repository.ErrNotFound
		}
		if inquiry != nil {
			row, err := repository.InquiryByID(ctx, tx, *inquiry, false)
			if err != nil || row.BuyerID != p.AccountID || row.DesignerAccount != d.AccountID {
				return invalid("inquiry_id must be an inquiry of yours with this designer")
			}
		}
		ids := make([]string, 0, len(lines))
		for _, l := range lines {
			ids = append(ids, l.PostID)
		}
		offers, err := repository.WholesaleOffers(ctx, tx, d.ID, ids)
		if err != nil {
			return err
		}
		var units int
		var total int64
		perLook := map[string]int{}
		cur := ""
		writes := make([]repository.OrderLineWrite, 0, len(lines))
		for _, l := range lines {
			o, ok := offers[l.PostID]
			if !ok {
				return invalid("Every line must be a look this designer offers wholesale")
			}
			if cur != "" && o.Currency != cur {
				return invalid("An order is in one currency; split looks priced in different currencies into separate orders")
			}
			cur = o.Currency
			units += l.Quantity
			total += o.PriceMinor * int64(l.Quantity)
			perLook[l.PostID] += l.Quantity
			writes = append(writes, repository.OrderLineWrite{PostID: l.PostID, SizeLabel: l.SizeLabel, Quantity: l.Quantity, UnitPriceMinor: o.PriceMinor})
		}
		for _, id := range ids {
			if o := offers[id]; perLook[id] < o.MinUnits {
				return belowMinimum(fmt.Sprintf("%s needs at least %d units across its sizes", o.Caption, o.MinUnits),
					map[string]any{"post_id": id, "min_units": o.MinUnits, "min_order_units": terms.MinOrderUnits, "min_order_minor": terms.MinOrderMinor})
			}
		}
		if units < terms.MinOrderUnits {
			return belowMinimum(fmt.Sprintf("This designer's minimum is %d units in all", terms.MinOrderUnits),
				map[string]any{"min_order_units": terms.MinOrderUnits, "min_order_minor": terms.MinOrderMinor, "total_units": units})
		}
		if terms.MinOrderMinor != nil {
			if terms.Currency == nil || *terms.Currency != cur {
				return invalid("This designer sets an order minimum in " + strOrEmpty(terms.Currency) + "; order looks priced in that currency")
			}
			if total < *terms.MinOrderMinor {
				return belowMinimum("The order is below this designer's minimum value",
					map[string]any{"min_order_units": terms.MinOrderUnits, "min_order_minor": terms.MinOrderMinor, "total_minor": total})
			}
		}
		id, err := repository.InsertWholesaleOrder(ctx, tx, p.AccountID, d.ID, d.AccountID, inquiry, cur, note, writes)
		if err != nil {
			return err
		}
		buyer, err := repository.BuyerByAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, note2(d.AccountID, "wholesale_order", id, "wholesale_order",
			say("n.wholesale_order_sent", "store", buyer.StoreName, "units", strconv.Itoa(units)), buyer)); err != nil {
			return err
		}
		row, err := repository.WholesaleOrderByID(ctx, tx, id, false)
		if err != nil {
			return err
		}
		out, err = s.wholesaleOrderOut(ctx, tx, p, row)
		return err
	})
	if out != nil {
		s.signWholesaleOrder(ctx, out)
	}
	return out, err
}

// note2 builds a trade notification whose actor is the buyer.
func note2(to, kind, ref, refKind string, text func(string) string, buyer *model.BuyerProfile) note {
	return note{To: to, Kind: kind, PayloadRef: ref, RefKind: refKind, Msg: text,
		Actor: &model.Actor{Username: buyer.Person.Username, AvatarURL: buyer.Person.AvatarURL, AccountID: buyer.Person.ID}}
}

func validAs(as string) error {
	switch as {
	case "", "buyer", "designer":
		return nil
	}
	return invalid("as must be buyer or designer")
}

// MyWholesaleOrders is GET /me/wholesale-orders?as=&state=: the orders the caller is a party to.
func (s *Services) MyWholesaleOrders(ctx context.Context, p *Principal, as, state string, pg Paging) (any, error) {
	if err := validAs(as); err != nil {
		return nil, err
	}
	switch state {
	case "", "requested", "accepted", "declined", "cancelled", "fulfilled":
	default:
		return nil, invalid("state must be requested, accepted, declined, cancelled or fulfilled")
	}
	var list []model.WholesaleOrder
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		rows, err := repository.WholesaleOrdersOf(ctx, tx, p.AccountID, as, state, pg.Offset, pg.Limit+1)
		if err != nil {
			return err
		}
		for i := range rows {
			o, err := s.wholesaleOrderOut(ctx, tx, p, &rows[i])
			if err != nil {
				return err
			}
			list = append(list, *o)
		}
		return nil
	})
	for i := range list {
		s.signWholesaleOrder(ctx, &list[i])
	}
	return page(list, pg), err
}

func (s *Services) partyOrder(ctx context.Context, tx pgx.Tx, p *Principal, id string, lock bool) (*repository.WholesaleOrderRow, error) {
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	row, err := repository.WholesaleOrderByID(ctx, tx, id, lock)
	if err != nil {
		return nil, err
	}
	if row.BuyerID != p.AccountID && row.DesignerAccount != p.AccountID {
		return nil, repository.ErrNotFound
	}
	return row, nil
}

// WholesaleOrder is GET /wholesale-orders/{id}.
func (s *Services) WholesaleOrder(ctx context.Context, p *Principal, id string) (*model.WholesaleOrder, error) {
	var out *model.WholesaleOrder
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.partyOrder(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		out, err = s.wholesaleOrderOut(ctx, tx, p, row)
		return err
	})
	if out != nil {
		s.signWholesaleOrder(ctx, out)
	}
	return out, err
}

// LinePriceInput adjusts the unit price of one line when the designer accepts.
type LinePriceInput struct {
	LineID         string `json:"line_id"`
	UnitPriceMinor int64  `json:"unit_price_minor"`
}

// OrderAcceptInput is the body of POST /wholesale-orders/{id}/accept.
type OrderAcceptInput struct {
	Note         string           `json:"note"`
	LeadTimeDays *int             `json:"lead_time_days"`
	Lines        []LinePriceInput `json:"lines"`
}

// OrderNoteInput is the body of the decline routes.
type OrderNoteInput struct {
	Note string `json:"note"`
}

// moveOrder runs one transition: who may do it, the states it leaves, the state it enters and the notice the other party gets.
func (s *Services) moveOrder(ctx context.Context, p *Principal, id, to string, from []string, byDesigner bool, note string, lead *int, adjust map[string]int64, notice func(row *repository.WholesaleOrderRow, store string) (string, func(string) string)) (*model.WholesaleOrder, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	var out *model.WholesaleOrder
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.partyOrder(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if (row.DesignerAccount == p.AccountID) != byDesigner {
			if byDesigner {
				return forbiddenReason("designer_only", "Only the designer answers an order", nil)
			}
			return forbiddenReason("buyer_only", "Only the buyer cancels an order", nil)
		}
		for line := range adjust {
			ok := false
			for _, l := range row.Lines {
				ok = ok || l.ID == line
			}
			if !ok {
				return invalid("line_id must be a line of this order")
			}
		}
		moved, err := repository.MoveOrder(ctx, tx, row.ID, to, from, note, lead)
		if err != nil {
			return err
		}
		if !moved {
			return orderState("This order is " + row.State + " and can't move to " + to)
		}
		if to == "accepted" {
			if err := repository.ConfirmLinePrices(ctx, tx, row.ID, adjust); err != nil {
				return err
			}
		}
		other, store := row.BuyerID, row.StoreName
		if !byDesigner {
			other = row.DesignerAccount
		}
		kind, text := notice(row, store)
		who, err := repository.AccountPerson(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, note0(other, kind, row.ID, "wholesale_order", text, who)); err != nil {
			return err
		}
		fresh, err := repository.WholesaleOrderByID(ctx, tx, row.ID, false)
		if err != nil {
			return err
		}
		out, err = s.wholesaleOrderOut(ctx, tx, p, fresh)
		return err
	})
	if out != nil {
		s.signWholesaleOrder(ctx, out)
	}
	return out, err
}

func note0(to, kind, ref, refKind string, text func(string) string, who *model.PersonRef) note {
	return note{To: to, Kind: kind, PayloadRef: ref, RefKind: refKind, Msg: text,
		Actor: &model.Actor{Username: who.Username, AvatarURL: who.AvatarURL, AccountID: who.ID}}
}

// AcceptWholesaleOrder is POST /wholesale-orders/{id}/accept: the designer confirms or adjusts the unit prices and names the lead time.
func (s *Services) AcceptWholesaleOrder(ctx context.Context, p *Principal, id string, in OrderAcceptInput) (*model.WholesaleOrder, error) {
	note, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	if in.LeadTimeDays != nil && (*in.LeadTimeDays < 1 || *in.LeadTimeDays > 365) {
		return nil, invalid("lead_time_days must be 1-365")
	}
	adjust := map[string]int64{}
	for _, l := range in.Lines {
		if !validUUID(l.LineID) || l.UnitPriceMinor <= 0 {
			return nil, invalid("Each adjusted line needs a line_id and a unit_price_minor above zero")
		}
		adjust[l.LineID] = l.UnitPriceMinor
	}
	lead := in.LeadTimeDays
	if lead == nil {
		var def *int
		if err := s.as(ctx, p, func(tx pgx.Tx) error {
			if p.DesignerID == nil {
				return nil
			}
			t, err := repository.WholesaleOf(ctx, tx, *p.DesignerID)
			if err == nil {
				def = &t.LeadTimeDays
			}
			return err
		}); err != nil {
			return nil, err
		}
		lead = def
	}
	return s.moveOrder(ctx, p, id, "accepted", []string{"requested"}, true, note, lead, adjust, func(row *repository.WholesaleOrderRow, _ string) (string, func(string) string) {
		return "wholesale_order_decision", say("n.wholesale_order_accepted")
	})
}

// DeclineWholesaleOrder is POST /wholesale-orders/{id}/decline: the designer says why.
func (s *Services) DeclineWholesaleOrder(ctx context.Context, p *Principal, id string, in OrderNoteInput) (*model.WholesaleOrder, error) {
	note, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	if note == "" {
		return nil, invalid("Say why the order was declined")
	}
	return s.moveOrder(ctx, p, id, "declined", []string{"requested"}, true, note, nil, nil, func(row *repository.WholesaleOrderRow, _ string) (string, func(string) string) {
		return "wholesale_order_decision", say("n.wholesale_order_declined", "note", note)
	})
}

// CancelWholesaleOrder is POST /wholesale-orders/{id}/cancel: the buyer takes an order back before the designer accepts it.
func (s *Services) CancelWholesaleOrder(ctx context.Context, p *Principal, id string) (*model.WholesaleOrder, error) {
	return s.moveOrder(ctx, p, id, "cancelled", []string{"requested"}, false, "", nil, nil, func(row *repository.WholesaleOrderRow, store string) (string, func(string) string) {
		return "wholesale_order", say("n.wholesale_order_cancelled", "store", store)
	})
}

// FulfillWholesaleOrder is POST /wholesale-orders/{id}/fulfill: the designer marks an accepted order delivered.
func (s *Services) FulfillWholesaleOrder(ctx context.Context, p *Principal, id string) (*model.WholesaleOrder, error) {
	return s.moveOrder(ctx, p, id, "fulfilled", []string{"accepted"}, true, "", nil, nil, func(row *repository.WholesaleOrderRow, _ string) (string, func(string) string) {
		return "wholesale_order_decision", say("n.wholesale_order_fulfilled")
	})
}

// ── Samples ─────────────────────────────────────────────────────────────

// SampleInput is the body of POST /designers/{username}/sample-requests.
type SampleInput struct {
	PostID    string `json:"post_id"`
	SizeLabel string `json:"size_label"`
	Note      string `json:"note"`
}

func (s *Services) sampleOut(ctx context.Context, tx pgx.Tx, p *Principal, row *repository.SampleRow) (*model.SampleRequest, error) {
	out := row.SampleRequest
	out.As = "buyer"
	if row.DesignerAccount == p.AccountID {
		out.As = "designer"
	}
	buyer, err := repository.AccountPerson(ctx, tx, row.BuyerID)
	if err != nil {
		return nil, err
	}
	designer, err := repository.AccountPerson(ctx, tx, row.DesignerAccount)
	if err != nil {
		return nil, err
	}
	out.Buyer, out.Designer = *buyer, *designer
	return &out, nil
}

func (s *Services) signSample(ctx context.Context, r *model.SampleRequest) *model.SampleRequest {
	r.ImageURL = s.thumb(ctx, r.ImageKey)
	return r
}

// RequestSample is POST /designers/{username}/sample-requests: a verified buyer asks for one sample of a wholesale look.
func (s *Services) RequestSample(ctx context.Context, p *Principal, username string, in SampleInput) (*model.SampleRequest, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(in.PostID) {
		return nil, invalid("post_id must be a look")
	}
	size, err := cleanSize(in.SizeLabel)
	if err != nil {
		return nil, err
	}
	note, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	var out *model.SampleRequest
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireVerifiedBuyer(ctx, tx, p); err != nil {
			return err
		}
		d, err := repository.DesignerByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		if d.AccountID == p.AccountID {
			return invalid("You can't ask yourself")
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
			return err
		}
		terms, err := repository.WholesaleOf(ctx, tx, d.ID)
		if err != nil {
			return err
		}
		if !terms.Enabled {
			return repository.ErrNotFound
		}
		offers, err := repository.WholesaleOffers(ctx, tx, d.ID, []string{in.PostID})
		if err != nil {
			return err
		}
		if _, ok := offers[in.PostID]; !ok {
			return invalid("post_id must be a look this designer offers wholesale")
		}
		if open, err := repository.OpenSampleExists(ctx, tx, p.AccountID, in.PostID, size); err != nil {
			return err
		} else if open {
			return conflict("sample_open", "You already asked for this sample")
		}
		id, err := repository.InsertSampleRequest(ctx, tx, p.AccountID, d.ID, d.AccountID, in.PostID, size, note)
		if err != nil {
			return err
		}
		buyer, err := repository.BuyerByAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, note2(d.AccountID, "sample_request", id, "sample_request",
			say("n.sample_requested", "store", buyer.StoreName, "item", offers[in.PostID].Caption, "size", size), buyer)); err != nil {
			return err
		}
		row, err := repository.SampleByID(ctx, tx, id, false)
		if err != nil {
			return err
		}
		out, err = s.sampleOut(ctx, tx, p, row)
		return err
	})
	if out != nil {
		s.signSample(ctx, out)
	}
	return out, err
}

// MySampleRequests is GET /me/sample-requests?as=&state=.
func (s *Services) MySampleRequests(ctx context.Context, p *Principal, as, state string, pg Paging) (any, error) {
	if err := validAs(as); err != nil {
		return nil, err
	}
	switch state {
	case "", "requested", "approved", "shipped", "declined":
	default:
		return nil, invalid("state must be requested, approved, shipped or declined")
	}
	var list []model.SampleRequest
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		rows, err := repository.SamplesOf(ctx, tx, p.AccountID, as, state, pg.Offset, pg.Limit+1)
		if err != nil {
			return err
		}
		for i := range rows {
			o, err := s.sampleOut(ctx, tx, p, &rows[i])
			if err != nil {
				return err
			}
			list = append(list, *o)
		}
		return nil
	})
	for i := range list {
		s.signSample(ctx, &list[i])
	}
	return page(list, pg), err
}

// moveSample is moveOrder for sample requests; only the designer answers.
func (s *Services) moveSample(ctx context.Context, p *Principal, id, to string, from []string, note string, text func(string) string) (*model.SampleRequest, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	var out *model.SampleRequest
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.SampleByID(ctx, tx, id, true)
		if err != nil {
			return err
		}
		if row.BuyerID != p.AccountID && row.DesignerAccount != p.AccountID {
			return repository.ErrNotFound
		}
		if row.DesignerAccount != p.AccountID {
			return forbiddenReason("designer_only", "Only the designer answers a sample request", nil)
		}
		moved, err := repository.MoveSample(ctx, tx, row.ID, to, from, note)
		if err != nil {
			return err
		}
		if !moved {
			return conflict("sample_state", "This request is "+row.State+" and can't move to "+to)
		}
		who, err := repository.AccountPerson(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, note0(row.BuyerID, "sample_decision", row.ID, "sample_request", text, who)); err != nil {
			return err
		}
		fresh, err := repository.SampleByID(ctx, tx, row.ID, false)
		if err != nil {
			return err
		}
		out, err = s.sampleOut(ctx, tx, p, fresh)
		return err
	})
	if out != nil {
		s.signSample(ctx, out)
	}
	return out, err
}

// ApproveSample is POST /sample-requests/{id}/approve.
func (s *Services) ApproveSample(ctx context.Context, p *Principal, id string, in OrderNoteInput) (*model.SampleRequest, error) {
	note, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	return s.moveSample(ctx, p, id, "approved", []string{"requested"}, note, say("n.sample_approved"))
}

// DeclineSample is POST /sample-requests/{id}/decline: the designer says why.
func (s *Services) DeclineSample(ctx context.Context, p *Principal, id string, in OrderNoteInput) (*model.SampleRequest, error) {
	note, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	if note == "" {
		return nil, invalid("Say why the request was declined")
	}
	return s.moveSample(ctx, p, id, "declined", []string{"requested"}, note, say("n.sample_declined", "note", note))
}

// ShipSample is POST /sample-requests/{id}/ship: the designer marks an approved sample sent, with a shipping note.
func (s *Services) ShipSample(ctx context.Context, p *Principal, id string, in OrderNoteInput) (*model.SampleRequest, error) {
	note, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	return s.moveSample(ctx, p, id, "shipped", []string{"approved"}, note, say("n.sample_shipped"))
}

// ── Line sheet ──────────────────────────────────────────────────────────

// csvCell stops a spreadsheet reading a caption as a formula.
func csvCell(v string) string {
	if v != "" && strings.ContainsAny(v[:1], "=+-@\t\r") {
		return "'" + v
	}
	return v
}

// majorAmount writes a minor-unit amount in the currency's own decimals.
func majorAmount(minor int64, code string) string {
	exp := currency.Exponent(code)
	if exp == 0 {
		return strconv.FormatInt(minor, 10)
	}
	pow := int64(1)
	for i := 0; i < exp; i++ {
		pow *= 10
	}
	return fmt.Sprintf("%d.%0*d", minor/pow, exp, minor%pow)
}

// LineSheetCSV is GET /designers/{username}/wholesale/line-sheet.csv: the priced look list for a verified buyer, or the designer's own.
func (s *Services) LineSheetCSV(ctx context.Context, p *Principal, username string) (string, error) {
	var looks []model.WholesaleLook
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		own := d.AccountID == p.AccountID
		if !own {
			if err := requireVerifiedBuyer(ctx, tx, p); err != nil {
				return err
			}
			if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
				return err
			}
			t, err := repository.WholesaleOf(ctx, tx, d.ID)
			if err != nil {
				return err
			}
			if !t.Enabled {
				return repository.ErrNotFound
			}
		}
		looks, err = repository.WholesaleLooks(ctx, tx, d.ID, own, 0, 500)
		return err
	})
	if err != nil {
		return "", err
	}
	var b strings.Builder
	w := csv.NewWriter(&b)
	_ = w.Write([]string{"Look", "Caption", "Wholesale Price", "Currency", "Minimum Units"})
	for i, l := range looks {
		price := ""
		if l.PriceMinor != nil {
			price = majorAmount(*l.PriceMinor, l.Currency)
		}
		cap := csvCell(strings.TrimSpace(l.Caption))
		if utf8.RuneCountInString(cap) > 200 {
			cap = string([]rune(cap)[:200])
		}
		_ = w.Write([]string{fmt.Sprintf("Look %d", i+1), cap, price, l.Currency, strconv.Itoa(l.MinUnits)})
	}
	w.Flush()
	return b.String(), w.Error()
}
