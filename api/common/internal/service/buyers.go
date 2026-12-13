package service

import (
	"context"
	"regexp"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const (
	maxOpenInquiries = 3
	maxQuoteUnits    = 100000
)

var currencyCode = regexp.MustCompile(`^[A-Z]{3}$`)

// BuyerInput is the body of PUT /me/buyer-profile: it turns the buyer role on and replaces the store details.
type BuyerInput struct {
	StoreName string `json:"store_name"`
	StoreType string `json:"store_type"`
	City      string `json:"city"`
	Country   string `json:"country"`
	Website   string `json:"website"`
	About     string `json:"about"`
}

func (in BuyerInput) write() (w repository.BuyerWrite, err error) {
	if w.StoreName, err = tidy(in.StoreName, 120, "Store name"); err != nil {
		return w, err
	}
	if w.StoreName == "" {
		return w, invalid("Store name is required")
	}
	if w.StoreType = in.StoreType; w.StoreType != "retail_buyer" && w.StoreType != "boutique" {
		return w, invalid("store_type must be retail_buyer or boutique")
	}
	if w.City, err = tidy(in.City, 80, "City"); err != nil {
		return w, err
	}
	if w.Country, err = tidy(in.Country, 80, "Country"); err != nil {
		return w, err
	}
	if w.Website, err = webURL(in.Website, "Website"); err != nil {
		return w, err
	}
	if w.About = strings.TrimSpace(in.About); utf8.RuneCountInString(w.About) > 600 || hasControl(w.About, true) {
		return w, invalid("About is at most 600 characters")
	}
	return w, nil
}

// MyBuyer is GET /me/buyer-profile.
func (s *Services) MyBuyer(ctx context.Context, p *Principal) (*model.BuyerProfile, error) {
	var out *model.BuyerProfile
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if err = requireBuyer(ctx, tx, p); err != nil {
			return err
		}
		out, err = repository.BuyerByAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// SaveBuyer is PUT /me/buyer-profile.
func (s *Services) SaveBuyer(ctx context.Context, p *Principal, in BuyerInput) (*model.BuyerProfile, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	w, err := in.write()
	if err != nil {
		return nil, err
	}
	var out *model.BuyerProfile
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := businessRole(ctx, tx, p, "Buyer"); err != nil {
			return err
		}
		if err := repository.SaveBuyer(ctx, tx, p.AccountID, w); err != nil {
			return err
		}
		if err := repository.SetRole(ctx, tx, p.AccountID, repository.RoleBuyer, true); err != nil {
			return err
		}
		out, err = repository.BuyerByAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// LeaveBuyer is DELETE /me/buyer-profile: the role goes, the details stay for a return, open inquiries close.
func (s *Services) LeaveBuyer(ctx context.Context, p *Principal) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE wholesale_inquiry SET state = 'closed' WHERE buyer_id = $1 AND state = 'open'`, p.AccountID); err != nil {
			return err
		}
		return repository.SetRole(ctx, tx, p.AccountID, repository.RoleBuyer, false)
	})
}

// RequestBuyerVerification is POST /me/buyer-profile/verification.
func (s *Services) RequestBuyerVerification(ctx context.Context, p *Principal, in VerificationInput) (*model.BuyerProfile, error) {
	if err := s.requestVerification(ctx, p, repository.TableBuyer, in, func(tx pgx.Tx) error { return requireBuyer(ctx, tx, p) }); err != nil {
		return nil, err
	}
	return s.MyBuyer(ctx, p)
}

// ── What a designer offers ──────────────────────────────────────────────

// WholesaleInput is the body of PUT /me/wholesale.
type WholesaleInput struct {
	Enabled       bool    `json:"enabled"`
	MinOrderUnits int     `json:"min_order_units"`
	MinOrderMinor *int64  `json:"min_order_minor"`
	Currency      *string `json:"currency"`
	LeadTimeDays  int     `json:"lead_time_days"`
	Terms         string  `json:"terms"`
}

func (in WholesaleInput) terms() (t model.WholesaleTerms, err error) {
	t = model.WholesaleTerms{Enabled: in.Enabled, MinOrderUnits: in.MinOrderUnits, MinOrderMinor: in.MinOrderMinor, Currency: in.Currency, LeadTimeDays: in.LeadTimeDays}
	if t.MinOrderUnits < 1 || t.MinOrderUnits > maxQuoteUnits {
		return t, invalid("min_order_units must be 1-100000")
	}
	if t.LeadTimeDays < 1 || t.LeadTimeDays > 365 {
		return t, invalid("lead_time_days must be 1-365")
	}
	if t.MinOrderMinor != nil && *t.MinOrderMinor <= 0 {
		return t, invalid("min_order_minor must be above zero")
	}
	if t.Currency != nil && !currencyCode.MatchString(*t.Currency) {
		return t, invalid("currency must be a three-letter code such as NGN")
	}
	if t.MinOrderMinor != nil && t.Currency == nil {
		return t, invalid("currency is required with min_order_minor")
	}
	t.Terms, err = tidy(in.Terms, 1000, "Terms")
	return t, err
}

// MyWholesale is GET /me/wholesale: the designer's terms and every look they set a price on.
func (s *Services) MyWholesale(ctx context.Context, p *Principal) (map[string]any, error) {
	designerID, err := requireDesigner(p, "Wholesale is for designer accounts")
	if err != nil {
		return nil, err
	}
	out := map[string]any{}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		t, err := repository.WholesaleOf(ctx, tx, designerID)
		if err != nil {
			return err
		}
		looks, err := repository.WholesaleLooks(ctx, tx, designerID, true, 0, 200)
		if err != nil {
			return err
		}
		out["terms"], out["looks"] = t, looks
		return nil
	})
	if looks, ok := out["looks"].([]model.WholesaleLook); ok {
		out["looks"] = s.signWholesaleLooks(ctx, looks, false)
	}
	return out, err
}

func (s *Services) signWholesaleLooks(ctx context.Context, looks []model.WholesaleLook, lock bool) []model.WholesaleLook {
	for i := range looks {
		looks[i].ImageURL = s.thumb(ctx, looks[i].ImageKey)
		if lock {
			looks[i].PriceMinor = nil
		}
	}
	return looks
}

// SaveWholesale is PUT /me/wholesale.
func (s *Services) SaveWholesale(ctx context.Context, p *Principal, in WholesaleInput) (*model.WholesaleTerms, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	designerID, err := requireDesigner(p, "Wholesale is for designer accounts")
	if err != nil {
		return nil, err
	}
	t, err := in.terms()
	if err != nil {
		return nil, err
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error { return repository.SaveWholesale(ctx, tx, p.AccountID, designerID, t) })
	if err != nil {
		return nil, err
	}
	err = s.as(ctx, p, func(tx pgx.Tx) (err error) {
		out, err := repository.WholesaleOf(ctx, tx, designerID)
		t = *out
		return err
	})
	return &t, err
}

// LookWholesaleInput is the body of PUT /me/wholesale/looks/{post_id}.
type LookWholesaleInput struct {
	PriceMinor int64  `json:"price_minor"`
	Currency   string `json:"currency"`
	MinUnits   int    `json:"min_units"`
	Visible    *bool  `json:"visible"`
}

// SaveLookWholesale is PUT /me/wholesale/looks/{post_id}: the designer prices one look for buyers.
func (s *Services) SaveLookWholesale(ctx context.Context, p *Principal, postID string, in LookWholesaleInput) error {
	if err := active(p); err != nil {
		return err
	}
	designerID, err := requireDesigner(p, "Wholesale is for designer accounts")
	if err != nil {
		return err
	}
	if !validUUID(postID) {
		return repository.ErrNotFound
	}
	switch {
	case in.PriceMinor <= 0:
		return invalid("price_minor must be above zero")
	case !currencyCode.MatchString(in.Currency):
		return invalid("currency must be a three-letter code such as NGN")
	case in.MinUnits < 1 || in.MinUnits > maxQuoteUnits:
		return invalid("min_units must be 1-100000")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.OwnLookPost(ctx, tx, designerID, postID)
		if err != nil {
			return err
		}
		if !ok {
			return repository.ErrNotFound
		}
		return repository.SavePostWholesale(ctx, tx, p.AccountID, postID, in.PriceMinor, in.Currency, in.MinUnits, in.Visible == nil || *in.Visible)
	})
}

// DeleteLookWholesale is DELETE /me/wholesale/looks/{post_id}.
func (s *Services) DeleteLookWholesale(ctx context.Context, p *Principal, postID string) error {
	if !validUUID(postID) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.DeletePostWholesale(ctx, tx, p.AccountID, postID)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
}

// DesignerWholesale is GET /designers/{username}/wholesale: the buyer's view of the collection.
func (s *Services) DesignerWholesale(ctx context.Context, p *Principal, username string, pg Paging) (*model.WholesaleCollection, error) {
	var out *model.WholesaleCollection
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		own := d.AccountID == p.AccountID
		if !own {
			if err := requireBuyer(ctx, tx, p); err != nil {
				return err
			}
			if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
				return err
			}
		}
		t, err := repository.WholesaleOf(ctx, tx, d.ID)
		if err != nil {
			return err
		}
		if !t.Enabled && !own {
			return repository.ErrNotFound
		}
		status := "verified"
		if !own {
			if status, err = repository.BuyerStatus(ctx, tx, p.AccountID); err != nil {
				return err
			}
		}
		looks, err := repository.WholesaleLooks(ctx, tx, d.ID, own, pg.Offset, pg.Limit)
		if err != nil {
			return err
		}
		person, err := repository.AccountPerson(ctx, tx, d.AccountID)
		if err != nil {
			return err
		}
		locked := status != "verified"
		out = &model.WholesaleCollection{Designer: *person, Terms: *t, Looks: looks, PricesLocked: locked}
		return nil
	})
	if out != nil {
		out.Looks = s.signWholesaleLooks(ctx, out.Looks, out.PricesLocked)
	}
	return out, err
}

// ── Inquiries: a thread between a buyer and a designer ──────────────────

// InquiryInput is the body of POST /designers/{username}/wholesale-inquiries.
type InquiryInput struct {
	Subject string   `json:"subject"`
	Message string   `json:"message"`
	PostIDs []string `json:"post_ids"`
}

func (s *Services) inquiryOut(ctx context.Context, tx pgx.Tx, p *Principal, row *repository.InquiryRow, withMessages bool) (*model.WholesaleInquiry, error) {
	out := row.WholesaleInquiry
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
	if withMessages {
		if out.Messages, err = repository.WholesaleMessages(ctx, tx, row.ID); err != nil {
			return nil, err
		}
	}
	return &out, nil
}

// StartInquiry is POST /designers/{username}/wholesale-inquiries: a buyer asks for minimums, pricing and lead time.
func (s *Services) StartInquiry(ctx context.Context, p *Principal, username string, in InquiryInput) (*model.WholesaleInquiry, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	subject, err := tidy(in.Subject, 120, "Subject")
	if err != nil {
		return nil, err
	}
	body := strings.TrimSpace(in.Message)
	switch {
	case subject == "":
		return nil, invalid("Subject is required")
	case utf8.RuneCountInString(body) < 1 || utf8.RuneCountInString(body) > 2000 || hasControl(body, true):
		return nil, invalid("Message must be 1-2000 characters")
	case len(in.PostIDs) > 20:
		return nil, invalid("Name at most 20 looks")
	}
	for _, id := range in.PostIDs {
		if !validUUID(id) {
			return nil, invalid("post_ids must be looks")
		}
	}
	var out *model.WholesaleInquiry
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireBuyer(ctx, tx, p); err != nil {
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
		t, err := repository.WholesaleOf(ctx, tx, d.ID)
		if err != nil {
			return err
		}
		if !t.Enabled {
			return repository.ErrNotFound
		}
		if n, err := repository.CountOpenInquiries(ctx, tx, p.AccountID, d.ID); err != nil {
			return err
		} else if n >= maxOpenInquiries {
			return conflict("too_many_inquiries", "Close an open inquiry to this designer before asking again")
		}
		id, err := repository.InsertInquiry(ctx, tx, p.AccountID, d.ID, d.AccountID, subject)
		if err != nil {
			return err
		}
		if _, err := repository.InsertWholesaleMessage(ctx, tx, id, p.AccountID, body, nil, in.PostIDs); err != nil {
			return err
		}
		buyer, err := repository.BuyerByAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, note{To: d.AccountID, Kind: "wholesale_inquiry", PayloadRef: id, RefKind: "wholesale_inquiry",
			Msg: say("n.wholesale_inquiry", "store", buyer.StoreName, "subject", subject), Actor: &model.Actor{Username: buyer.Person.Username, AvatarURL: buyer.Person.AvatarURL, AccountID: p.AccountID}}); err != nil {
			return err
		}
		row, err := repository.InquiryByID(ctx, tx, id, false)
		if err != nil {
			return err
		}
		out, err = s.inquiryOut(ctx, tx, p, row, true)
		return err
	})
	return out, err
}

// MyInquiries is GET /me/wholesale-inquiries?state=: the threads the caller is a party to, as buyer or as designer.
func (s *Services) MyInquiries(ctx context.Context, p *Principal, state string, pg Paging) (any, error) {
	switch state {
	case "", "open", "closed":
	default:
		return nil, invalid("state must be open or closed")
	}
	var list []model.WholesaleInquiry
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		rows, err := repository.InquiriesOf(ctx, tx, p.AccountID, state, pg.Offset, pg.Limit+1)
		if err != nil {
			return err
		}
		for i := range rows {
			o, err := s.inquiryOut(ctx, tx, p, &rows[i], false)
			if err != nil {
				return err
			}
			list = append(list, *o)
		}
		return nil
	})
	return page(list, pg), err
}

func (s *Services) partyInquiry(ctx context.Context, tx pgx.Tx, p *Principal, id string, lock bool) (*repository.InquiryRow, error) {
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	row, err := repository.InquiryByID(ctx, tx, id, lock)
	if err != nil {
		return nil, err
	}
	if row.BuyerID != p.AccountID && row.DesignerAccount != p.AccountID {
		return nil, repository.ErrNotFound
	}
	return row, nil
}

// Inquiry is GET /wholesale-inquiries/{id}: the thread.
func (s *Services) Inquiry(ctx context.Context, p *Principal, id string) (*model.WholesaleInquiry, error) {
	var out *model.WholesaleInquiry
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.partyInquiry(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		out, err = s.inquiryOut(ctx, tx, p, row, true)
		return err
	})
	return out, err
}

// ReplyInput is the body of POST /wholesale-inquiries/{id}/messages; only the designer's reply carries a quote.
type ReplyInput struct {
	Body  string                `json:"body"`
	Quote *model.WholesaleQuote `json:"quote"`
}

// ReplyInquiry is POST /wholesale-inquiries/{id}/messages.
func (s *Services) ReplyInquiry(ctx context.Context, p *Principal, id string, in ReplyInput) (*model.WholesaleMessage, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	body := strings.TrimSpace(in.Body)
	if n := utf8.RuneCountInString(body); n < 1 || n > 2000 || hasControl(body, true) {
		return nil, invalid("Message must be 1-2000 characters")
	}
	if q := in.Quote; q != nil {
		if q.MinUnits < 1 || q.MinUnits > maxQuoteUnits || q.UnitPriceMinor <= 0 || q.LeadTimeDays < 1 || q.LeadTimeDays > 365 || !currencyCode.MatchString(q.Currency) {
			return nil, invalid("A quote needs min_units, unit_price_minor, a three-letter currency and lead_time_days")
		}
	}
	var out *model.WholesaleMessage
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.partyInquiry(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if row.State != "open" {
			return conflict("inquiry_closed", "This inquiry is closed")
		}
		asDesigner := row.DesignerAccount == p.AccountID
		if in.Quote != nil && !asDesigner {
			return forbiddenReason("quote_designer_only", "Only the designer sends a quote", nil)
		}
		other := row.DesignerAccount
		if asDesigner {
			other = row.BuyerID
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, other)); err != nil {
			return err
		}
		if out, err = repository.InsertWholesaleMessage(ctx, tx, row.ID, p.AccountID, body, in.Quote, nil); err != nil {
			return err
		}
		who, err := repository.AccountPerson(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		return notify(ctx, tx, note{To: other, Kind: "wholesale_message", PayloadRef: row.ID, RefKind: "wholesale_inquiry",
			Msg: say("n.wholesale_reply", "user", who.Username, "subject", row.Subject), Actor: &model.Actor{Username: who.Username, AvatarURL: who.AvatarURL, AccountID: p.AccountID}})
	})
	return out, err
}

// CloseInquiry is POST /wholesale-inquiries/{id}/close.
func (s *Services) CloseInquiry(ctx context.Context, p *Principal, id string) (*model.WholesaleInquiry, error) {
	var out *model.WholesaleInquiry
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.partyInquiry(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if row.State == "open" {
			if err := repository.CloseInquiry(ctx, tx, row.ID); err != nil {
				return err
			}
		}
		if row, err = repository.InquiryByID(ctx, tx, row.ID, false); err != nil {
			return err
		}
		out, err = s.inquiryOut(ctx, tx, p, row, true)
		return err
	})
	return out, err
}
