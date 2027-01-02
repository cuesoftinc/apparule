package service

import (
	"cmp"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/payroute"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

// transitions is order-lifecycle.md §1; web/src/models/entities/order.ts
// is the client copy.
var transitions = map[string][]string{
	"requested":   {"quoted", "declined", "cancelled"},
	"quoted":      {"paid", "cancelled"},
	"paid":        {"in_progress", "refunded", "disputed"},
	"in_progress": {"shipped", "disputed"},
	"shipped":     {"delivered", "disputed"},
	"disputed":    {"delivered", "refunded"},
}

// AutoReleaseAfter is how long a shipped order waits for the shopper before it
// confirms itself and the held payment is released (order-lifecycle.md §1,
// A-7); the shopper is reminded at 7 and 12 days, and a dispute stops the
// clock.
const AutoReleaseAfter = 14 * 24 * time.Hour

// ReleaseClockStart is when the auto-release window opens: the carrier's
// delivery when one is tracked, otherwise the day the designer shipped. The
// order sweep, the order's own release date and the designer's pending rows all
// read it, so a tracked delivery moves every one of them together.
func ReleaseClockStart(shippedAt, carrierDeliveredAt *time.Time) *time.Time {
	if carrierDeliveredAt != nil {
		return carrierDeliveredAt
	}
	return shippedAt
}

func canTransition(from, to string) bool {
	for _, t := range transitions[from] {
		if t == to {
			return true
		}
	}
	return false
}

func invalidTransition(from, to string) *Error {
	return conflict("invalid_transition", fmt.Sprintf("Cannot move an order from %s to %s", from, to))
}

func (s *Services) Orders(ctx context.Context, p *Principal, role string, pg Paging) (any, error) {
	var rows []*repository.OrderRow
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		rows, err = repository.ListOrders(ctx, tx, p.AccountID, role, pg.Offset, pg.Limit+1)
		return err
	})
	var list []model.Order
	for _, o := range rows { // signed after the transaction closes
		list = append(list, *s.orderOut(ctx, o))
	}
	return page(list, pg), err
}

func (s *Services) Order(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	var row *repository.OrderRow
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		var sh *model.Shipment
		if row, sh, err = repository.GetOrderWithShipment(ctx, tx, id); err != nil {
			return err
		}
		shipView(row, sh, p.AccountID)
		return nil
	})
	if err != nil {
		return nil, err
	}
	out := s.orderOut(ctx, row)
	if out.Review, err = s.orderReview(ctx, p, row); err != nil {
		return nil, err
	}
	return out, nil
}

// attachShipment adds the order's shipping, as the viewer may see it.
func (s *Services) attachShipment(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, viewer string) error {
	sh, err := repository.GetShipment(ctx, tx, o.ID)
	shipView(o, sh, viewer)
	return err
}

type RequestInput struct {
	// SessionID is a set the buyer picked in an app that asks for one. It must be theirs; its values stand, and the vault fills its gaps.
	SessionID string `json:"session_id"`
	// PhotoMeasures names the measures whose newer photo reading the buyer picked over the value they typed.
	PhotoMeasures []string        `json:"photo_measures"`
	Notes         string          `json:"notes"`
	Fabric        string          `json:"fabric"`
	Colour        string          `json:"colour"`
	BudgetCents   *int64          `json:"budget_cents"`
	TargetDate    *string         `json:"target_date"`
	Delivery      *model.Delivery `json:"delivery"`
}

// CreateRequest submits a commission with a frozen measurement snapshot
// (flows/request.md; order-lifecycle.md §1).
func (s *Services) CreateRequest(ctx context.Context, p *Principal, postID string, in RequestInput) (*model.Order, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	d := in.Delivery
	if d == nil || d.RecipientName == "" || d.Phone == "" || d.Line1 == "" || d.City == "" || d.State == "" || d.Country == "" {
		return nil, invalid("Delivery address is incomplete")
	}
	if s.Shipping != nil {
		d.Country = strings.ToUpper(strings.TrimSpace(d.Country))
		if errs := shipping.Validate(addressOf(*d)); len(errs) > 0 {
			return nil, fieldsInvalid("address_invalid", "The delivery address needs fixing", errs)
		}
	}
	if len([]rune(in.Notes)) > 1000 {
		return nil, invalid("Notes are at most 1000 characters")
	}
	in.Fabric, in.Colour = strings.TrimSpace(in.Fabric), strings.TrimSpace(in.Colour)
	if len([]rune(in.Fabric)) > 60 || len([]rune(in.Colour)) > 60 {
		return nil, invalid("Fabric and colour are at most 60 characters")
	}
	if in.TargetDate != nil {
		needed, err := time.Parse("2006-01-02", *in.TargetDate)
		if err != nil {
			return nil, invalid("target_date must be YYYY-MM-DD")
		}
		if needed.Before(s.Now().UTC().Truncate(24 * time.Hour)) {
			return nil, invalid("target_date can't be in the past")
		}
	}
	var row *repository.OrderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		author, err := s.visiblePost(ctx, tx, p, postID)
		if err != nil {
			return err
		}
		// What the request is checked against is read in one round trip, and checked in the order it was read.
		facts := repository.ReadRequestFacts(ctx, tx, p.AccountID, p.SelfCustomerID, author.DesignerID, in.SessionID, postID)
		if facts.DesignerErr != nil {
			return facts.DesignerErr
		}
		designer := facts.Designer
		// A-2: posts of designers without verified KYC don't take requests.
		if author.AccountID == p.AccountID {
			return conflict("post_unavailable", "You can't request your own outfit")
		}
		if designer.PayoutAccount.KYCState != "verified" {
			return conflict("post_unavailable", "This designer isn't taking requests yet")
		}
		// Three escrow-timeout strikes in 90 days pause the designer's posts until staff clear it (flows/designer.md §3).
		if facts.PausedErr != nil {
			return facts.PausedErr
		} else if facts.Paused != nil {
			return conflict("post_unavailable", "This designer isn't taking requests right now")
		}
		session := facts.Session
		if facts.SessionErr != nil || session != nil && (session.CustomerID != p.SelfCustomerID || session.Status != "complete") {
			return &Error{Status: http.StatusUnprocessableEntity, Code: "snapshot_invalid", Message: "The selected measurement session is not usable"}
		}
		if facts.ValuesErr != nil {
			return facts.ValuesErr
		}
		if facts.CountErr != nil {
			return facts.CountErr
		}
		if facts.ForPost {
			return conflict("duplicate_request", "You already have an open request for this outfit")
		}
		if facts.Open >= s.Config.Limits.OpenRequests || facts.Today >= s.Config.Limits.RequestsPerDay {
			return rateLimited(time.Hour, "You have too many open requests")
		}
		cur, err := requestCurrency(facts)
		if err != nil {
			return err
		}
		if err := s.checkChoice(facts, in.Fabric, in.Colour); err != nil {
			return err
		}
		// Frozen copy: later vault changes never mutate an order (§5).
		taken := orderMeasurements(facts.Values, facts.Template, in.SessionID)
		values := frozen(taken, in.PhotoMeasures)
		values.Missing = missingMeasures(taken, facts.Values, facts.Template)
		if len(values.Measurements) == 0 {
			return &Error{Status: http.StatusUnprocessableEntity, Code: "snapshot_invalid", Message: "The selected measurement session is not usable"}
		}
		thumb := ""
		if author.ThumbKey != nil {
			thumb = *author.ThumbKey
		}
		id, err := repository.InsertOrder(ctx, tx, repository.NewOrder{
			PostID: postID, PostCaption: author.Caption, PostThumbKey: thumb, CustomerAccountID: p.AccountID,
			DesignerID: designer.ID, DesignerAccountID: designer.AccountID, Notes: in.Notes, Fabric: in.Fabric, Colour: in.Colour, BudgetCents: in.BudgetCents,
			TargetDate: in.TargetDate, Delivery: *d, Snapshot: values, Currency: cur,
		})
		if err != nil {
			return err
		}
		eventID, at, err := repository.AddOrderEvent(ctx, tx, id, "requested", "customer")
		if err != nil {
			return err
		}
		o, err := repository.GetOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		// The thread opens with what was asked and the measurements attached (R5, R14).
		if _, _, err := repository.InsertMessage(ctx, tx, repository.NewThreadMessage{RequestID: id, AuthorAccountID: p.AccountID, Body: openingMessage(o, values)}); err != nil {
			return err
		}
		if err := s.publishTransition(ctx, tx, o, "", "requested", "customer", eventID, at); err != nil {
			return err
		}
		title := lookName(author.Caption)
		if err := notify(ctx, tx, note{To: designer.AccountID, Kind: "status_change", PayloadRef: id, RefKind: "request", NewRequest: true,
			Msg: say("n.order_requested", "user", p.Username, "title", title, "order", o.OrderNumber), Actor: s.actor(ctx, tx, p), ThumbKey: optional(thumb)}); err != nil {
			return err
		}
		row = o
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.orderOut(ctx, row), nil
}

// checkChoice holds the fabric and colour a request names to the options the
// post's designer described: a look with options takes one of them for each,
// a look without takes any text or none.
func (s *Services) checkChoice(facts *repository.RequestFacts, fabric, colour string) error {
	if facts.GarmentErr != nil {
		return facts.GarmentErr
	}
	garment := facts.Garment
	if garment == nil {
		return nil
	}
	if n := len(garment.Fabrics); n > 0 {
		ok := false
		for _, f := range garment.Fabrics {
			ok = ok || strings.EqualFold(f.Name, fabric)
		}
		if !ok {
			return &Error{Status: http.StatusUnprocessableEntity, Code: "choice_invalid", Message: "Pick one of the fabrics this look is made in"}
		}
	}
	if n := len(garment.Colours); n > 0 {
		ok := false
		for _, c := range garment.Colours {
			ok = ok || strings.EqualFold(c.Name, colour)
		}
		if !ok {
			return &Error{Status: http.StatusUnprocessableEntity, Code: "choice_invalid", Message: "Pick one of the colours this look is made in"}
		}
	}
	return nil
}

// openingMessage is the first line of an order thread: the choice, the date
// needed and a note that the measurements travel with the request.
func openingMessage(o *repository.OrderRow, v model.SnapshotValues) string {
	parts := []string{"Order requested."}
	if o.Fabric != "" {
		parts = append(parts, "Fabric: "+o.Fabric+".")
	}
	if o.Colour != "" {
		parts = append(parts, "Colour: "+o.Colour+".")
	}
	if o.TargetDate != nil {
		parts = append(parts, "Needed by "+*o.TargetDate+".")
	}
	parts = append(parts, fmt.Sprintf("My measurements (%d, taken %s) are attached.", len(v.Measurements), v.MeasuredAt.UTC().Format("2006-01-02")))
	for _, line := range []string{toFloorLine(v.Measurements), lessCertainLine(v.Measurements)} {
		if line != "" {
			parts = append(parts, line)
		}
	}
	return strings.Join(parts, " ")
}

// toFloorLine names the lengths taken to the floor. The apps in the stores show a length's bare name: said here, no tailor cuts it as the
// finished one.
func toFloorLine(ms []model.SnapshotValue) string {
	names, several := measureNames(ms, func(m model.SnapshotValue) bool { return m.ToFloor })
	switch {
	case names == "":
		return ""
	case several:
		return "My " + names + " are measured to the floor, barefoot. They are not the finished lengths."
	default:
		return "My " + names + " is measured to the floor, barefoot. It is not the finished length."
	}
}

// lessCertainLine names the measures a photo reads less well, never their values. The apps in the stores show an order's measures without the
// mark: said here, their tailor knows which ones to ask about.
func lessCertainLine(ms []model.SnapshotValue) string {
	names, several := measureNames(ms, func(m model.SnapshotValue) bool { return m.LessCertain })
	switch {
	case names == "":
		return ""
	case several:
		return "My " + names + " were read from photos and are less certain. You may want to confirm them with me."
	default:
		return "My " + names + " was read from photos and is less certain. You may want to confirm it with me."
	}
}

// measureNames joins the names of the measures that are of the kind asked for, and says whether there are several.
func measureNames(ms []model.SnapshotValue, is func(model.SnapshotValue) bool) (names string, several bool) {
	var out []string
	for _, m := range ms {
		if is(m) {
			out = append(out, strings.ToLower(mail.MeasureLabel(m.Name, false)))
		}
	}
	n := len(out)
	if n < 2 {
		return strings.Join(out, ""), false
	}
	return strings.Join(out[:n-1], ", ") + " and " + out[n-1], true
}

// errOrderCurrency refuses a request when neither the post nor its designer
// names the currency the quote would be in.
var errOrderCurrency = conflict("post_unavailable", "This designer can't take requests until they add their country")

// requestCurrency is the currency a request is quoted and paid in: the
// designer's payout currency, never the client's and never an assumed one
// (ReadRequestFacts read the designer's country). A look priced in another
// currency (its designer's country changed since) is not requestable until it
// is priced again: its amount is never relabelled.
func requestCurrency(f *repository.RequestFacts) (string, error) {
	if f.CurrencyErr != nil {
		return "", f.CurrencyErr
	}
	setup, err := payoutSetupOf(f.Place)
	if err != nil {
		return "", err
	}
	if own := strings.ToUpper(f.Currency); own != "" && own != setup.Currency {
		return "", conflict("price_currency_changed", "This look is priced in "+own+" but its designer is now paid in "+setup.Currency+"; ask them to price it again")
	}
	return setup.Currency, nil
}

// OrderMeasurements is GET /me/order-measurements: what the request form shows before it is sent, by the rule the order itself follows.
func (s *Services) OrderMeasurements(ctx context.Context, p *Principal) (*model.OrderMeasurements, error) {
	var values []repository.OrderValue
	var template *string
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		values, template, err = repository.OrderValues(ctx, tx, p.SelfCustomerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	taken := orderMeasurements(values, template, "")
	return &model.OrderMeasurements{Measurements: taken, Missing: missingMeasures(taken, values, template)}, nil
}

// missingMeasures names what an order goes without: the measures of the buyer's list that none of the values it takes covers.
func missingMeasures(taken []model.OrderMeasurement, values []repository.OrderValue, template *string) []string {
	out := []string{}
	has := func(name string) bool {
		return slices.ContainsFunc(taken, func(m model.OrderMeasurement) bool { return m.Name == name })
	}
	for _, name := range measureList(template) {
		if !has(name) {
			out = append(out, name)
		}
	}
	// With no list chosen, the measures a photo gave and an order leaves out are still named.
	for _, v := range values {
		if template == nil && !has(v.Name) && !slices.Contains(out, v.Name) {
			out = append(out, v.Name)
		}
	}
	return out
}

// measureList is the names of a template's measures in its order, nil when none is chosen.
func measureList(template *string) []string {
	if template == nil {
		return nil
	}
	var names []string
	for _, m := range Templates[*template] {
		names = append(names, m.Name)
	}
	return names
}

// typedFormRounding is how far a photo reading moves through that form: inches with one decimal, then centimetres with one decimal.
const typedFormRounding = 0.1

// orderMeasurements is what an order takes for each measure: the value of the set the buyer picked, if their app asks for one, else the newest
// value they typed, else the newest read from photos. A photo reading comes as photoRead gives it, marked where it is
// less certain, and such a reading never takes the place of a typed value. A measure outside the buyer's list is left out unless the picked set holds it: a list changed since would send another body's measures.
func orderMeasurements(values []repository.OrderValue, template *string, pickedID string) []model.OrderMeasurement {
	list := measureList(template)
	rank := func(name string) int {
		if i := slices.Index(list, name); i >= 0 {
			return i
		}
		return len(list)
	}
	readings := map[string][]repository.OrderValue{} // every photo reading so far, as stored
	typed, photo, picked := map[string]model.SnapshotValue{}, map[string]model.SnapshotValue{}, map[string]model.SnapshotValue{}
	inPicked := map[string]bool{}
	for _, v := range values {
		inSet := pickedID != "" && v.SessionID == pickedID
		inPicked[v.Name] = inPicked[v.Name] || inSet
		if v.TypedSet && v.MeasuredAt.Before(repository.TypedFormFixed) {
			for _, r := range slices.Backward(readings[v.Name]) {
				if math.Abs(r.ValueCM-v.ValueCM) < typedFormRounding+0.01 && r.MeasuredAt.Before(v.MeasuredAt) {
					v = r
					break
				}
			}
		}
		out := model.SnapshotValue{Name: v.Name, ValueCM: v.ValueCM, Source: "manual_correction", ToFloor: v.ToFloor, MeasuredAt: v.MeasuredAt}
		into := typed
		if !v.Typed {
			readings[v.Name] = append(readings[v.Name], v)
			r := photoRead(v.Method, v.Template, template, v.Name, v.HeightCM, v.ValueCM)
			out.ValueCM, out.ToFloor, out.LessCertain = r.cm, out.ToFloor || r.toFloor, r.lessCertain
			out.Source, out.Method, into = "pipeline", v.Method, photo
		}
		if old, ok := into[v.Name]; !ok || !v.MeasuredAt.Before(old.MeasuredAt) {
			into[v.Name] = out
		}
		if inSet {
			picked[v.Name] = out
		}
	}
	out := []model.OrderMeasurement{}
	for name := range inPicked {
		if list != nil && rank(name) == len(list) && !inPicked[name] {
			continue
		}
		read, hasRead := photo[name]
		own, hasOwn := typed[name]
		if v, ok := picked[name]; ok && !(v.LessCertain && hasOwn) {
			out = append(out, model.OrderMeasurement{SnapshotValue: v})
		} else if hasOwn {
			m := model.OrderMeasurement{SnapshotValue: own}
			if hasRead && !read.LessCertain && read.MeasuredAt.After(own.MeasuredAt) {
				m.Photo = &read
			}
			out = append(out, m)
		} else if hasRead {
			out = append(out, model.OrderMeasurement{SnapshotValue: read})
		}
	}
	slices.SortFunc(out, func(a, b model.OrderMeasurement) int {
		return cmp.Or(rank(a.Name)-rank(b.Name), strings.Compare(a.Name, b.Name))
	})
	return out
}

// frozen is the copy an order keeps: each value with its own source and date, and the photo reading where the buyer picked it. One value read
// from photos names the whole copy by the method that read it (the newest one's), which is what shows the estimate line on orders whose values carry no source.
func frozen(ms []model.OrderMeasurement, photo []string) model.SnapshotValues {
	out := model.SnapshotValues{Method: "manual", Measurements: []model.SnapshotValue{}}
	var newestPhoto time.Time
	for _, m := range ms {
		v := m.SnapshotValue
		if m.Photo != nil && slices.Contains(photo, m.Name) {
			v = *m.Photo
		}
		if v.Source == "pipeline" && !v.MeasuredAt.Before(newestPhoto) {
			out.Method, newestPhoto = v.Method, v.MeasuredAt
		}
		if v.MeasuredAt.After(out.MeasuredAt) {
			out.MeasuredAt = v.MeasuredAt
		}
		out.Measurements = append(out.Measurements, v)
	}
	return out
}

// orderAction loads an order for an actor and runs fn under its row lock.
func (s *Services) orderAction(ctx context.Context, p *Principal, id, role string, fn func(tx pgx.Tx, o *repository.OrderRow) error) (*model.Order, error) {
	var row *repository.OrderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		o, err := repository.LockOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		switch role {
		case "customer":
			if o.CustomerAccountID != p.AccountID {
				return repository.ErrNotFound
			}
		case "designer":
			if o.DesignerAccountID != p.AccountID {
				return repository.ErrNotFound
			}
		}
		if err := fn(tx, o); err != nil {
			return err
		}
		var sh *model.Shipment
		if row, sh, err = repository.GetOrderWithShipment(ctx, tx, id); err != nil {
			return err
		}
		shipView(row, sh, p.AccountID)
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.orderOut(ctx, row), nil
}

// move applies a transition, publishes it for commerce, and notifies.
func (s *Services) move(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, to, actor string, change repository.OrderChange) error {
	if !canTransition(o.Status, to) {
		return invalidTransition(o.Status, to)
	}
	eventID, at, err := repository.Transition(ctx, tx, o.ID, o.Status, to, actor, change)
	if errors.Is(err, repository.ErrConflict) {
		return invalidTransition(o.Status, to)
	}
	if err != nil {
		return err
	}
	from := o.Status
	o.Status = to
	if change.QuoteCents != nil {
		o.QuoteCents = change.QuoteCents
	}
	return s.publishTransition(ctx, tx, o, from, to, actor, eventID, at)
}

// publishTransition queues orders.transition (§6.3). commerce acts on the
// money edges; it gets everything a decision needs in the message.
func (s *Services) publishTransition(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, from, to, actor, eventID string, at time.Time) error {
	if from == "" {
		return nil // creation is not a transition commerce cares about
	}
	msg := map[string]any{"request_id": o.ID, "transition_id": eventID, "from": from, "to": to, "actor": actor,
		"occurred_at": at.UTC().Format(time.RFC3339Nano)}
	if o.QuoteCents != nil {
		msg["quote"] = money{Amount: *o.QuoteCents, Currency: o.Currency}
	}
	if o.Payment != nil && o.Reference != nil && o.Payment.State != "pending" {
		pay := map[string]any{"reference": *o.Reference, "provider": o.Payment.Provider,
			"amount": money{Amount: o.Payment.AmountCents, Currency: o.Payment.Currency}}
		if o.ProviderRef != nil {
			pay["provider_transaction_id"] = *o.ProviderRef
		}
		if o.Payment.RefundedCents > 0 {
			pay["refunded"] = money{Amount: o.Payment.RefundedCents, Currency: o.Payment.Currency}
		}
		msg["payment"] = pay
	}
	if o.Payment != nil && o.Payment.ShippingCents > 0 {
		msg["shipping"] = money{Amount: o.Payment.ShippingCents, Currency: o.Currency}
	}
	if o.Payment != nil && o.Payment.InsuranceCents > 0 {
		msg["insurance"] = money{Amount: o.Payment.InsuranceCents, Currency: o.Currency}
	}
	// A card dispute with the provider holds the money: nothing is paid out or
	// refunded while it is open, and a lost one already took the money back.
	if (to == "delivered" || to == "refunded") && o.Payment != nil && (o.Payment.Chargeback == "open" || o.Payment.Chargeback == "lost") {
		return nil
	}
	if to == "delivered" {
		// Every way a payout is asked for again ends here: the sweep, a verified payout account, a card dispute won.
		if settled, err := repository.PayoutSettledByHand(ctx, tx, o.ID); err != nil {
			return err
		} else if settled {
			slog.WarnContext(ctx, "payout not asked for: staff settled it by hand", "step", "payouts", "request_id", o.ID)
			return nil
		}
	}
	if to == "delivered" && payoutQueued(o) {
		// The payout waits for the designer's payout account to be verified again.
		return repository.QueuePayout(ctx, tx, o.ID)
	}
	if to == "delivered" {
		// A payout that was resent goes out under its own reference, whoever asks for it again (the retry sweep too).
		if attempt, err := repository.PayoutAttempt(ctx, tx, o.ID); err != nil {
			return err
		} else if attempt > 0 {
			msg["payout_attempt"] = attempt
		}
		if rec := payoutRecipient(o); rec != nil {
			msg["payout_recipient"] = rec
		}
		// The refund is the agreed one, or what a card dispute already took back if that is more.
		if o.Payment != nil {
			if refund := max(o.RefundCents, o.Payment.RefundedCents); refund > 0 {
				msg["refund"] = money{Amount: refund, Currency: o.Payment.Currency}
			}
		}
	}
	return repository.Enqueue(ctx, tx, kafka.EventOrdersTransition, o.ID, msg)
}

// partyNote notifies the other party of a transition.
func (s *Services) partyNote(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, to, kind string, msg func(string) string, actor *model.Actor) error {
	return notify(ctx, tx, note{To: to, Kind: kind, PayloadRef: o.ID, RefKind: "request", Msg: msg, Actor: actor,
		ThumbKey: optional(o.PostThumbKey)})
}

func (s *Services) Cancel(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	return s.orderAction(ctx, p, id, "customer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if err := s.move(ctx, tx, o, "cancelled", "customer", repository.OrderChange{}); err != nil {
			return err
		}
		return s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change",
			say("n.order_cancelled", "user", o.Customer.Username, "order", o.OrderNumber), &model.Actor{Username: o.Customer.Username, AccountID: o.CustomerAccountID})
	})
}

// Quote quotes (requested -> quoted) or requotes while quoted (flows/
// designer.md §2).
// Quote prices a request in the order's own currency, which is the designer's
// payout currency. A currency the caller names must be that one; it never
// changes what the order is quoted in.
func (s *Services) Quote(ctx context.Context, p *Principal, id string, quoteCents int64, dueAt, currency string) (*model.Order, error) {
	if quoteCents <= 0 {
		return nil, invalid("quote_cents must be a positive integer")
	}
	due, err := time.Parse(time.RFC3339, dueAt)
	if err != nil {
		if d, err2 := time.Parse("2006-01-02", dueAt); err2 == nil {
			due = d
		} else {
			return nil, invalid("due_at must be a date")
		}
	}
	return s.orderAction(ctx, p, id, "designer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if c := strings.ToUpper(strings.TrimSpace(currency)); c != "" && c != strings.ToUpper(o.Currency) {
			return invalid("This order is quoted in " + o.Currency + "; send quote_cents in " + o.Currency + " or leave currency out")
		}
		// The quote is in the order's currency, which must still be the one the designer is paid in.
		setup, err := payoutSetupOf(o.DesignerCountry)
		if err != nil {
			return err
		}
		if setup.Currency != o.Currency {
			return conflict("payout_currency_changed", "This order is in "+o.Currency+" but you are now paid in "+setup.Currency+"; decline it and ask for a new request")
		}
		if o.Status == "quoted" {
			// A checkout in progress settles against the amount it started with.
			if err := s.releaseHold(ctx, tx, o); err != nil {
				return err
			}
			if err := repository.Requote(ctx, tx, o.ID, quoteCents, due); err != nil {
				return err
			}
		} else if err := s.move(ctx, tx, o, "quoted", "designer", repository.OrderChange{QuoteCents: &quoteCents, DueAt: &due}); err != nil {
			return err
		}
		return s.partyNote(ctx, tx, o, o.CustomerAccountID, "quote",
			say("n.order_quoted", "user", o.Designer.Username, "order", o.OrderNumber), &model.Actor{Username: o.Designer.Username, AccountID: o.DesignerAccountID})
	})
}

var declineReasons = map[string]bool{"workload": true, "out_of_specialty": true, "budget_too_low": true, "timeline_too_tight": true, "other": true}

func (s *Services) Decline(ctx context.Context, p *Principal, id, reason string) (*model.Order, error) {
	if !declineReasons[reason] {
		return nil, invalid("Decline reason is required")
	}
	return s.orderAction(ctx, p, id, "designer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if err := s.move(ctx, tx, o, "declined", "designer", repository.OrderChange{DeclineReason: &reason}); err != nil {
			return err
		}
		return s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change",
			say("n.order_declined", "user", o.Designer.Username, "order", o.OrderNumber), &model.Actor{Username: o.Designer.Username, AccountID: o.DesignerAccountID})
	})
}

func (s *Services) SetStatus(ctx context.Context, p *Principal, id, status string, tracking *string, parcel *shipping.Parcel) (*model.Order, error) {
	if status != "in_progress" && status != "shipped" {
		return nil, invalid("status must be in_progress or shipped")
	}
	if status == "shipped" {
		// The label is bought before the order moves, so a failed purchase leaves it in progress.
		label, err := s.buyLabel(ctx, p, id, parcel)
		if err != nil {
			return nil, err
		}
		if label != nil {
			tracking = &label.TrackingNumber
		}
	}
	return s.orderAction(ctx, p, id, "designer", func(tx pgx.Tx, o *repository.OrderRow) error {
		change := repository.OrderChange{}
		if status == "shipped" && tracking != nil && *tracking != "" {
			change.Tracking = tracking
		}
		if err := s.move(ctx, tx, o, status, "designer", change); err != nil {
			return err
		}
		text := say("n.order_started", "user", o.Designer.Username, "order", o.OrderNumber)
		if status == "shipped" {
			text = say("n.order_shipped", "order", o.OrderNumber)
			if change.Tracking != nil {
				text = say("n.order_shipped_tracking", "order", o.OrderNumber, "tracking", *change.Tracking)
			}
		}
		return s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change", text, &model.Actor{Username: o.Designer.Username, AccountID: o.DesignerAccountID})
	})
}

// orderProvider is the provider a currency settles through for money that is
// not a designer payout (event tickets): Paystack for the currencies it takes,
// Stripe for the rest, and whichever is configured when only one is. Empty
// means payments are not configured. A designer's order never uses it: see
// designerOrderProvider.
func (s *Services) orderProvider(cur string) string {
	paystack := s.Config.Paystack.PublicKey != ""
	stripe := s.Config.Ads.Stripe.Enabled()
	switch {
	case paystack && s.Config.Ads.PaystackTakes(cur):
		return "paystack"
	case stripe:
		return "stripe"
	case paystack:
		return "paystack"
	}
	return ""
}

// designerOrderProvider is the provider that charges a designer's order: the
// one that pays the designer out. Paystack pays naira only and a Stripe
// Connect transfer needs Stripe's own balance, so a charge on the other
// provider would leave the payout unfunded. When that provider is not
// configured the answer is empty (payments unavailable), never the other one.
func (s *Services) designerOrderProvider(setup payoutSetup) string {
	switch setup.Provider {
	case "paystack":
		if s.Config.Paystack.PublicKey != "" {
			return "paystack"
		}
	case "stripe":
		if s.Config.Ads.Stripe.Enabled() {
			return "stripe"
		}
	}
	return ""
}

// Pay starts the hosted checkout of a quoted order, through Paystack or
// Stripe by currency. The order becomes paid only when commerce settles the
// charge from the provider's webhook or a verified return (§6.3), never on
// the client's word.
func (s *Services) Pay(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	if err := s.refuseReviewSignUp(p, reviewSignUpBuy); err != nil {
		return nil, err
	}
	return s.pay(ctx, p, id)
}

// pay opens the checkout. The currency and the provider come from the
// designer's payout setup, read here at the moment of charging, so what is
// charged is what is paid out: an order whose currency is no longer its
// designer's payout currency is refused, and an order is never moved to the
// other provider (Paystack refusing a currency is a failed checkout, not a
// reason to charge on Stripe).
func (s *Services) pay(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	var orderNumber string
	o, err := s.orderActionWith(ctx, p, id, func(tx pgx.Tx, o *repository.OrderRow, out *model.Order) error {
		if o.Status != "quoted" || o.QuoteCents == nil {
			return conflict("invalid_transition", "Only a quoted order can be paid")
		}
		setup, err := payoutSetupOf(o.DesignerCountry)
		if err != nil {
			return err
		}
		if setup.Currency != o.Currency {
			return conflict("payout_currency_changed", "This order is in "+o.Currency+" but its designer is now paid in "+setup.Currency+"; ask for a new request")
		}
		provider := s.designerOrderProvider(setup)
		if provider == "" {
			return newErr(http.StatusServiceUnavailable, "provider_unavailable", "Payments are not configured")
		}
		var shipCents, insuranceCents int64
		// The shipment and the count of earlier checkouts are one round trip.
		sh, attempts, err := repository.PayFacts(ctx, tx, o.ID, s.Shipping != nil)
		if err != nil {
			return err
		}
		var chosen *shipping.Rate
		if s.Shipping != nil {
			if sh == nil || sh.Selected == nil {
				return conflict("shipping_required", "Choose how your order ships before paying")
			}
			if !s.Now().Before(sh.Selected.ExpiresAt) || sh.Selected.Currency != o.Currency {
				return conflict("shipping_expired", "That shipping price has expired; get new quotes")
			}
			shipCents, insuranceCents = sh.Selected.Total(), sh.Selected.InsuranceCents
			chosen = sh.Selected
		}
		total := *o.QuoteCents + shipCents
		// A new reference per checkout: a provider never sees one twice.
		reference := fmt.Sprintf("apr_%s_%d", strings.ReplaceAll(o.ID, "-", ""), attempts+1)
		ref, err := repository.StartPaymentVia(ctx, tx, o.ID, reference, o.Currency, total, provider)
		if err != nil {
			return err
		}
		if err := repository.FinishCheckout(ctx, tx, o.ID, ref, shipCents, insuranceCents, checkoutFingerprint(o, chosen)); err != nil {
			return err
		}
		orderNumber = o.OrderNumber
		checkout := &model.Checkout{Provider: provider, Reference: ref, AmountCents: total, ShippingCents: shipCents, InsuranceCents: insuranceCents, Currency: o.Currency, Email: p.Email}
		if provider == "paystack" {
			checkout.PublicKey = s.Config.Paystack.PublicKey
		}
		out.Checkout = checkout
		return nil
	})
	if err != nil || o == nil || o.Checkout == nil {
		return o, err
	}
	// The provider call runs after the order's transaction closed.
	c := o.Checkout
	if c.Provider == "stripe" {
		if err := s.startStripeOrderCheckout(ctx, p, o, orderNumber); err != nil {
			return nil, err
		}
		return o, nil
	}
	if s.Config.Paystack.APIKey == "" {
		return o, nil
	}
	page, err := s.paystackInitialize(ctx, p.Email, c.AmountCents, c.Currency, c.Reference, s.Config.Ads.PublicWebURL+"/orders/paid")
	if err != nil {
		slog.WarnContext(ctx, "Paystack hosted page not created", "step", "pay", "reference", c.Reference, "error", err)
		var refused *paystackRefusedError
		if errors.As(err, &refused) {
			// Paystack said no (a currency it does not take, a bad amount): the popup will say no too.
			s.releaseCheckout(ctx, c.Reference)
			return nil, newErr(http.StatusBadGateway, "provider_unavailable", "Payment could not be started")
		}
		// Paystack could not be reached: the inline popup (public key) still works without the hosted page.
		return o, nil
	}
	c.URL = page
	return o, s.DB.AsAccountPipelined(ctx, p.AccountID, func(b *pgx.Batch) {
		repository.QueueSetPaymentCheckout(b, c.Reference, c.Reference, page)
	}, func(br pgx.BatchResults) error { _, err := br.Exec(); return err })
}

// startStripeOrderCheckout opens Stripe's hosted page for the checkout just
// recorded and keeps its session beside the reference, so a return can be
// verified from the session.
func (s *Services) startStripeOrderCheckout(ctx context.Context, p *Principal, o *model.Order, orderNumber string) error {
	c := o.Checkout
	web := s.Config.Ads.PublicWebURL
	se, err := s.createStripeCheckoutTo(ctx, c.Reference, p.Email, "Apparule order #"+orderNumber, c.Currency, c.AmountCents,
		web+"/orders/paid?ref="+url.QueryEscape(c.Reference), web+"/orders/cancelled?ref="+url.QueryEscape(c.Reference))
	if err != nil {
		slog.WarnContext(ctx, "Stripe checkout not created", "step", "pay", "reference", c.Reference, "error", err)
		// No page exists to pay on, so nothing holds the order: free it now, not after the hold.
		s.releaseCheckout(ctx, c.Reference)
		return newErr(http.StatusBadGateway, "provider_unavailable", "Payment could not be started")
	}
	c.URL = se.URL
	return s.DB.AsAccountPipelined(ctx, p.AccountID, func(b *pgx.Batch) {
		repository.QueueSetPaymentCheckout(b, c.Reference, se.ID, se.URL)
	}, func(br pgx.BatchResults) error { _, err := br.Exec(); return err })
}

func (s *Services) orderActionWith(ctx context.Context, p *Principal, id string, fn func(tx pgx.Tx, o *repository.OrderRow, out *model.Order) error) (*model.Order, error) {
	var checkout *model.Checkout
	o, err := s.orderAction(ctx, p, id, "customer", func(tx pgx.Tx, o *repository.OrderRow) error {
		var tmp model.Order
		err := fn(tx, o, &tmp)
		checkout = tmp.Checkout
		return err
	})
	if o != nil {
		o.Checkout = checkout
	}
	return o, err
}

func (s *Services) ConfirmDelivery(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	return s.orderAction(ctx, p, id, "customer", func(tx pgx.Tx, o *repository.OrderRow) error {
		// A dispute freezes the payment until staff settle it; the shopper's
		// word no longer releases it.
		if o.Status == "disputed" {
			return conflict("under_dispute", "Support is settling this dispute; the payment stays held until they do")
		}
		return s.deliver(ctx, tx, o, "customer")
	})
}

// deliver moves an order to delivered; commerce releases the payout, so
// the designer is told it is coming.
func (s *Services) deliver(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, actor string) error {
	if err := s.move(ctx, tx, o, "delivered", actor, repository.OrderChange{}); err != nil {
		return err
	}
	if actor == "system" {
		if err := s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change",
			say("n.order_auto_delivered", "order", o.OrderNumber), nil); err != nil {
			return err
		}
	}
	return s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change",
		say("n.order_delivered_payout", "order", o.OrderNumber), nil)
}

var disputeReasons = map[string]bool{"not_received": true, "not_as_described": true, "size_wrong": true, "other": true, "overdue": true}

// RefundOpenAfter is how long past its due_at an unshipped order waits before
// the shopper may ask for a refund (order-lifecycle.md §1).
const RefundOpenAfter = 14 * 24 * time.Hour

// refundOpen is true while the sweep's refund_open event stands on a paid or
// in-progress order.
func refundOpen(o *repository.OrderRow) bool {
	if o.Status != "paid" && o.Status != "in_progress" {
		return false
	}
	for _, e := range o.Events {
		if e.Kind == "refund_open" {
			return true
		}
	}
	return false
}

// Dispute freezes the payout (either party, before delivery confirm).
func (s *Services) Dispute(ctx context.Context, p *Principal, id, reason string, detail *string) (*model.Order, error) {
	if !disputeReasons[reason] {
		return nil, invalid("A valid dispute reason is required")
	}
	return s.orderAction(ctx, p, id, "party", func(tx pgx.Tx, o *repository.OrderRow) error {
		actor, other := "customer", o.DesignerAccountID
		if o.DesignerAccountID == p.AccountID {
			actor, other = "designer", o.CustomerAccountID
		}
		if reason == "overdue" && (actor != "customer" || !refundOpen(o)) {
			return conflict("refund_not_open", "A refund can be requested 14 days after the due date")
		}
		if err := s.move(ctx, tx, o, "disputed", actor, repository.OrderChange{DisputeReason: &reason, DisputeDetail: detail}); err != nil {
			return err
		}
		return s.partyNote(ctx, tx, o, other, "status_change", say("n.order_disputed", "order", o.OrderNumber), nil)
	})
}

// ResolveDispute is ResolveDisputeWith for a settlement that gives nothing back in part.
func (s *Services) ResolveDispute(ctx context.Context, p *Principal, id, outcome string) (*model.Order, error) {
	return s.ResolveDisputeWith(ctx, p, id, outcome, 0)
}

// ResolveDisputeWith is support's call (order-lifecycle.md §2): delivered
// releases the payout, refunded refunds the customer, and partial_refund gives
// refundCents of the held payment back to the customer and releases the rest
// to the designer.
func (s *Services) ResolveDisputeWith(ctx context.Context, p *Principal, id, outcome string, refundCents int64) (*model.Order, error) {
	if !p.IsStaff {
		return nil, newErr(http.StatusForbidden, "forbidden", "Dispute resolution is staff-only")
	}
	if outcome != "delivered" && outcome != "refunded" && outcome != "partial_refund" {
		return nil, invalid("outcome must be delivered, refunded or partial_refund")
	}
	if (outcome == "partial_refund") != (refundCents != 0) {
		return nil, invalid("refund_cents goes with partial_refund and nothing else")
	}
	var row *repository.OrderRow
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		o, err := repository.LockOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := refuseOwnCase(p, o.CustomerAccountID, o.DesignerAccountID); err != nil {
			return err
		}
		if o.Status != "disputed" {
			return conflict("invalid_transition", "Only a disputed order can be resolved")
		}
		to := outcome
		change := repository.OrderChange{}
		if outcome == "partial_refund" {
			if o.Payment == nil || o.Payment.State != "held" {
				return conflict("no_held_payment", "There is no held payment to refund in part")
			}
			if refundCents < 0 || refundCents >= o.Payment.AmountCents {
				return invalid("refund_cents must be more than 0 and less than the payment; refund the whole payment with refunded")
			}
			switch terms, err := s.refundTerms(ctx, tx, o.ID); {
			case err != nil:
				return err
			case terms == RefundTermsBefore:
				return conflict("full_refund_only", "This order was paid before the terms changed: it is refunded in full or released")
			case terms == RefundTermsUnknown:
				return conflict("paid_time_unknown", "We don't know when this order was paid, so it can't be refunded in part")
			}
			to, change.RefundCents = "delivered", &refundCents
			o.RefundCents = refundCents
		}
		if err := s.move(ctx, tx, o, to, "moderator", change); err != nil {
			return err
		}
		for _, to := range []string{o.CustomerAccountID, o.DesignerAccountID} {
			if err := s.partyNote(ctx, tx, o, to, "status_change", say("n.dispute_resolved", "order", o.OrderNumber), nil); err != nil {
				return err
			}
		}
		row, err = repository.GetOrder(ctx, tx, id)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.orderOut(ctx, row), nil
}

// ── Threads ─────────────────────────────────────────────────────────────

// threadQuotes builds what each reply of an order thread quotes: a short
// preview of the message it answers (the text, else "Photo" or "N photos")
// and who wrote it. A quoted message that is gone leaves no quote.
func (s *Services) threadQuotes(ctx context.Context, tx pgx.Tx, requestID string, replyTo []string) (map[string]*model.ReplyQuote, error) {
	quoted, err := repository.QuotedThreadMessages(ctx, tx, requestID, replyTo)
	if err != nil || len(quoted) == 0 {
		return nil, err
	}
	var authors []string
	for _, q := range quoted {
		if !q.Staff {
			authors = append(authors, q.AuthorAccountID)
		}
	}
	peers, err := repository.PeersByID(ctx, tx, authors)
	if err != nil {
		return nil, err
	}
	out := map[string]*model.ReplyQuote{}
	for id, q := range quoted {
		row := repository.QuotedRow{ID: q.ID, Kind: "text", Photos: q.Photos}
		if q.Photos > 0 {
			row.Kind = "image"
		}
		if q.Body != "" {
			row.Body = &q.Body
		}
		quote := &model.ReplyQuote{ID: id, Kind: row.Kind, Preview: quotePreview(row, false)}
		if peer, ok := peers[q.AuthorAccountID]; ok && !q.Staff { // support's quote names no sender
			ref := peer.AccountRef
			quote.Sender = &ref
		}
		out[id] = quote
	}
	return out, nil
}

// Messages is GET /requests/{id}/messages: oldest first, or newest first when
// newestFirst is set (a thread read from the bottom up pages older rows).
func (s *Services) Messages(ctx context.Context, p *Principal, id string, pg Paging, newestFirst bool) (any, error) {
	var rows []repository.MessageRow
	var quotes map[string]*model.ReplyQuote
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetOrder(ctx, tx, id); err != nil {
			return err // party check (RLS)
		}
		var err error
		rows, err = repository.ListMessages(ctx, tx, id, pg.Offset, pg.Limit+1, newestFirst)
		if err != nil {
			return err
		}
		var replies []string
		for _, m := range rows {
			if m.ReplyToID != nil {
				replies = append(replies, *m.ReplyToID)
			}
		}
		quotes, err = s.threadQuotes(ctx, tx, id, replies)
		return err
	})
	if err != nil {
		return page([]model.ThreadMessage(nil), pg), err
	}
	return s.messagesOut(ctx, rows, quotes, pg)
}

// messagesOut signs each message's photos and attaches its quote, after the transaction has closed.
func (s *Services) messagesOut(ctx context.Context, rows []repository.MessageRow, quotes map[string]*model.ReplyQuote, pg Paging) (any, error) {
	var list []model.ThreadMessage
	for _, m := range rows {
		msg := m.ThreadMessage
		msg.Attachments = []model.MessageAttachment{}
		keys := m.AttachKeys
		if len(keys) == 0 && m.MediaKey != nil {
			keys = []string{*m.MediaKey}
		}
		for i, key := range keys {
			url, err := s.Store.SignedURL(ctx, key, time.Hour)
			if err != nil {
				return page([]model.ThreadMessage(nil), pg), err
			}
			if i == 0 {
				msg.ImageURL = &url
			}
			a := model.MessageAttachment{URL: url}
			if i < len(m.AttachIDs) {
				a.ID = m.AttachIDs[i]
			}
			msg.Attachments = append(msg.Attachments, a)
		}
		if m.ReplyToID != nil {
			msg.ReplyTo = quotes[*m.ReplyToID]
		}
		list = append(list, msg)
	}
	return page(list, pg), nil
}

// ThreadInput is POST /requests/{id}/messages: text and/or photos (up to ten,
// uploaded through attachment tickets and named by media_ids; image_url names
// one), optionally replying to an earlier message of the thread.
type ThreadInput struct {
	Body      string   `json:"body"`
	ImageURL  *string  `json:"image_url"`
	MediaIDs  []string `json:"media_ids"`
	ReplyToID string   `json:"reply_to_id"`
}

// threadMessagesPerMin bounds one account's order thread messages (a dated
// default, 10 Dec 2026).
const threadMessagesPerMin = 30

// AddMessage posts to an order thread (≤ 1000 chars, or photos alone; photos
// only as attachments uploaded through a ticket; order-lifecycle.md §5).
func (s *Services) AddMessage(ctx context.Context, p *Principal, id string, in ThreadInput) (*model.ThreadMessage, error) {
	body := strings.TrimSpace(in.Body)
	var photos []string
	for _, m := range in.MediaIDs {
		photos = append(photos, strings.ToLower(strings.TrimSpace(m)))
	}
	if len(photos) == 0 && in.ImageURL != nil && *in.ImageURL != "" {
		photos = []string{strings.ToLower(mediaIDFromURL(*in.ImageURL))}
	}
	if len(photos) > 0 {
		if err := checkPhotoIDs(photos); err != nil {
			return nil, err
		}
	}
	if len([]rune(body)) > 1000 || (body == "" && len(photos) == 0) {
		return nil, invalid("Message body must be 1-1000 characters")
	}
	replyTo := strings.ToLower(strings.TrimSpace(in.ReplyToID))
	if replyTo != "" && !validID(replyTo) {
		return nil, invalid("reply_to_id must be a message id")
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "thread_messages", Max: threadMessagesPerMin, Window: time.Minute}); err != nil {
		return nil, err
	}
	var out *model.ThreadMessage
	var keys []string        // each photo's object key, in order
	var staged []stagedImage // the tmp uploads to move into the order's folder
	var peer string          // the other party, pinged once the message is stored
	copied := false
	post := func(tx pgx.Tx) error {
		o, err := repository.GetOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		byDesigner := o.DesignerAccountID == p.AccountID
		other := o.DesignerAccountID
		if byDesigner {
			other = o.CustomerAccountID
		}
		keys, staged, peer = nil, nil, other
		if len(photos) > 0 {
			// Blocks lock the thread to order-essential messages; here that
			// means the thread stays open but no new attachments (§6.2).
			blocked, err := repository.Blocked(ctx, tx, p.AccountID, other)
			if err != nil {
				return err
			}
			if blocked {
				return newErr(http.StatusForbidden, "forbidden", "Attachments are off for this thread")
			}
			rows, err := repository.GetMedia(ctx, tx, photos)
			if err != nil {
				return err
			}
			byID := map[string]repository.MediaRow{}
			for _, r := range rows {
				byID[r.ID] = r
			}
			used, err := repository.PhotosInThreads(ctx, tx, photos)
			if err != nil {
				return err
			}
			if len(byID) != len(photos) || used > 0 {
				return invalid("Attach an image you uploaded for this order")
			}
			for _, mid := range photos {
				r := byID[mid]
				if r.AccountID != p.AccountID || r.Kind != "attachment" || r.RequestID == nil || *r.RequestID != id {
					return invalid("Attach an image you uploaded for this order")
				}
				key := r.Key
				if r.Stage == "tmp" {
					dst := fmt.Sprintf("%s/attachments/%s/%s.jpg", s.Store.Prefix(), id, mid)
					if copied {
						if err := repository.ConfirmMedia(ctx, tx, mid, dst); err != nil {
							return err
						}
						key = dst
					} else {
						staged = append(staged, stagedImage{ID: mid, TmpKey: r.Key, Dst: dst})
					}
				}
				keys = append(keys, key)
			}
		}
		if replyTo != "" {
			quoted, err := repository.QuotedThreadMessages(ctx, tx, id, []string{replyTo})
			if err != nil {
				return err
			}
			if _, ok := quoted[replyTo]; !ok {
				return invalid("You can only reply to a message in this thread")
			}
		}
		if len(staged) > 0 {
			return nil // validated only; the copy runs outside the transaction
		}
		nm := repository.NewThreadMessage{RequestID: id, AuthorAccountID: p.AccountID, ByDesigner: byDesigner, Body: body, MediaIDs: photos}
		if replyTo != "" {
			nm.ReplyToID = &replyTo
		}
		msgID, at, err := repository.InsertMessage(ctx, tx, nm)
		if err != nil {
			return err
		}
		author := p.AccountID
		if byDesigner {
			author = o.Designer.ID
		}
		out = &model.ThreadMessage{ID: msgID, RequestID: id, AuthorID: author, Body: body, Attachments: []model.MessageAttachment{}, CreatedAt: at}
		if replyTo != "" {
			out.ReplyToID = &replyTo
			quotes, err := s.threadQuotes(ctx, tx, id, []string{replyTo})
			if err != nil {
				return err
			}
			out.ReplyTo = quotes[replyTo]
		}
		return nil
	}
	if err := s.as(ctx, p, post); err != nil {
		return nil, err
	}
	if len(staged) > 0 {
		// The object copies hold no connection; the second pass re-checks the
		// order and the media rows before it confirms and posts.
		pending := staged
		for i, st := range pending {
			if err := s.Store.Copy(ctx, st.TmpKey, st.Dst); err != nil {
				for _, done := range pending[:i] {
					s.dropUnreferenced(ctx, done.Dst)
				}
				return nil, err
			}
		}
		copied = true
		if err := s.as(ctx, p, post); err != nil {
			for _, st := range pending {
				s.dropUnreferenced(ctx, st.Dst)
			}
			return nil, err
		}
		for _, st := range pending {
			_ = s.Store.Delete(ctx, st.TmpKey)
		}
	}
	for i, key := range keys {
		url, err := s.Store.SignedURL(ctx, key, time.Hour)
		if err != nil {
			return nil, err
		}
		if i == 0 {
			out.ImageURL = &url
		}
		out.Attachments = append(out.Attachments, model.MessageAttachment{ID: photos[i], URL: url})
	}
	// The other party's open thread reads the new message at once (the order id is the thread's id).
	s.ping(ctx, []string{peer}, id, out.ID)
	return out, nil
}

// StartAttachment reserves count image uploads (one by default, at most ten)
// for a party of the order, through the same attachment gate as a chat's
// photos: the same size caps and the same photo check.
func (s *Services) StartAttachment(ctx context.Context, p *Principal, id string, count int) (*model.MediaBatch, error) {
	if count < 0 || count > maxPhotos {
		return nil, invalid(fmt.Sprintf("A message carries at most %d photos", maxPhotos))
	}
	if count == 0 {
		count = 1
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		_, err := repository.GetOrder(ctx, tx, id)
		return err
	}); err != nil {
		return nil, err
	}
	return s.startBatch(ctx, p, "attachment", &id, count)
}

// ── Designer earnings and payout account (pages.md B8, B9) ──────────────

func (s *Services) Earnings(ctx context.Context, p *Principal) (*model.Earnings, error) {
	designerID, err := requireDesigner(p, "Earnings are available to designer profiles only")
	if err != nil {
		return nil, err
	}
	var out *model.Earnings
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if out, err = repository.Earnings(ctx, tx, designerID, AutoReleaseAfter); err != nil || out.Currency != "" {
			return err
		}
		// No payment yet: the totals read in the designer's own currency,
		// none when the profile names no country.
		facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if c, ok := country(facts.Country); ok && currency.Known(c.Currency) {
			out.Currency = c.Currency
		}
		return nil
	})
	return out, err
}

// SubmitPayoutAccount starts verifying a bank account: commerce resolves
// the name with Paystack and creates the transfer recipient, and the
// profile reads pending until its outcome arrives (pages.md B8 states). The
// bank is one the provider lists for the designer's own country (GET
// /designer/banks); the stored name is the provider's, never the code.
func (s *Services) SubmitPayoutAccount(ctx context.Context, p *Principal, bankCode, accountNumber string) (*model.PayoutAccount, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	// The store review account is never paid (flows/auth.md "Store review sign-in"), except on staging with a Paystack
	// test key (reviewMoneyTestAllowed), where no real money moves.
	if p.ReviewAccount && !reviewMoneyTestAllowed(logging.Env(), s.Config.Paystack.APIKey) {
		return nil, forbidden("payouts_unavailable", "Payout details can't be added to this account.")
	}
	if err := s.refuseReviewSignUp(p, reviewSignUpPayout); err != nil {
		return nil, err
	}
	if err := s.requireAdultPayouts(ctx, p); err != nil {
		return nil, err
	}
	listed, err := s.payoutBank(ctx, p, bankCode)
	if err != nil {
		return nil, err
	}
	bank := listed.Name
	if len(accountNumber) != 10 || strings.Trim(accountNumber, "0123456789") != "" {
		return nil, &Error{Status: http.StatusUnprocessableEntity, Code: "bank_resolution_failed", Message: "Could not resolve that account number"}
	}
	var out *model.PayoutAccount
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByID(ctx, tx, designerID)
		if err != nil {
			return err
		}
		attempt := uuid.NewString()
		if err := s.allowReviewPayouts(ctx, tx); err != nil {
			return err
		}
		if err := repository.StartPayoutAttempt(ctx, tx, designerID, attempt, bankCode, bank, accountNumber[6:]); err != nil {
			return err
		}
		if err := repository.Enqueue(ctx, tx, kafka.EventPayoutsRecipient, designerID, map[string]any{
			"designer_id": designerID, "attempt_id": attempt, "bank_code": bankCode, "account_number": accountNumber,
			"account_holder": d.DisplayName,
		}); err != nil {
			return err
		}
		d, err = repository.DesignerByID(ctx, tx, designerID)
		if err == nil {
			out = &d.PayoutAccount
		}
		return err
	})
	return out, err
}

func (s *Services) PayoutAccount(ctx context.Context, p *Principal) (*model.PayoutAccount, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	var d *repository.DesignerRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		d, err = repository.DesignerByID(ctx, tx, designerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	code, err := s.payoutCountryCode(ctx, p)
	if err != nil {
		return nil, err
	}
	if payroute.For(code) == payroute.Stripe {
		s.refreshConnect(ctx, d)
	}
	out := withRoute(d, code)
	return &out, nil
}

// ── Paystack webhooks (S-12) ────────────────────────────────────────────

var ErrBadSignature = errors.New("bad webhook signature")

// ReceiveWebhook verifies a Paystack webhook signed only with the legacy X-Paystack-Signature header.
func (s *Services) ReceiveWebhook(ctx context.Context, body []byte, signature string) error {
	return s.ReceivePaystackWebhook(ctx, body, "", signature)
}

// ReceivePaystackWebhook verifies Paystack's signature (Paystack-Signature with a whsec_ signing secret, or, while
// the secret key is still set, X-Paystack-Signature with it), ignores events about other products' money on
// the shared account, stores the money fields of Apparule's own before anything acts on them, and hands them to
// commerce with the order their reference names (a lookup, not a decision).
func (s *Services) ReceivePaystackWebhook(ctx context.Context, body []byte, signature, legacySignature string) error {
	scheme := ""
	switch {
	case verifyPaystackSignature(body, signature, s.Config.Paystack.WebhookSecrets, time.Now()):
		scheme = schemeSigningSecret
	case verifyLegacySignature(body, legacySignature, s.Config.Paystack.SecretKey):
		scheme = schemeSecretKey
	default:
		return ErrBadSignature
	}
	var evt struct {
		Event string          `json:"event"`
		Data  json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(body, &evt); err != nil || evt.Event == "" {
		return ErrBadSignature
	}
	var data struct {
		Reference string `json:"reference"`
	}
	_ = json.Unmarshal(evt.Data, &data)
	if evt.Event == "charge.success" && ownCharge(data.Reference) {
		// A charge settles only on what Paystack itself answers for its reference, never on the event's own fields.
		return s.settleVerifiedCharge(ctx, data.Reference, scheme)
	}
	if strings.HasPrefix(evt.Event, "transfer.") && strings.HasPrefix(data.Reference, ownTransferPrefix) {
		if ok, err := s.transferConfirmed(ctx, evt.Event, data.Reference, scheme); !ok || err != nil {
			return err
		}
	}
	sum := sha256.Sum256(body)
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		ours, err := paystackEventIsOurs(ctx, tx, evt.Event, evt.Data)
		if err != nil {
			return err // Paystack retries
		}
		if !ours {
			// Another product's event on the shared account: acknowledged, never stored, forwarded or alerted on.
			slog.InfoContext(ctx, "webhook event not ours; ignored", "step", "webhook", "event", evt.Event, "scheme", scheme)
			return nil
		}
		id, received, stored, err := repository.InsertProviderEvent(ctx, tx, "paystack", hex.EncodeToString(sum[:]), evt.Event, evt.Data)
		if err != nil || !stored {
			return err // a redelivery: already handed off
		}
		slog.InfoContext(ctx, "webhook event stored", "step", "webhook", "event", evt.Event, "scheme", scheme)
		if strings.HasPrefix(evt.Event, "charge.dispute.") {
			if c, ok := paystackChargeback(evt.Event, evt.Data); ok {
				// Paystack's dispute isn't fetched back (that needs another key scope), so every one acted on is
				// raised for a person to check against the dashboard.
				slog.ErrorContext(ctx, "money needs attention", "step", "webhook", "kind", "dispute_received", "event", evt.Event, "scheme", scheme)
				if err := s.onChargeback(ctx, tx, c); err != nil {
					return err
				}
			}
			return repository.MarkProviderEvent(ctx, tx, id, evt.Event)
		}
		var order, adCharge any
		if strings.HasPrefix(data.Reference, "adc_") {
			c, err := adChargeLookup(ctx, tx, data.Reference)
			if err != nil {
				return err
			}
			if c != nil {
				adCharge = c
			}
		} else if data.Reference != "" {
			if order, err = orderLookup(ctx, tx, data.Reference); err != nil {
				return err
			}
		}
		// Commerce gets what was stored: the money fields, nothing that names the payer.
		payload := repository.MoneyFields(evt.Data)
		msg := map[string]any{
			"provider_event_id": id, "provider": "paystack", "event": evt.Event,
			"received_at": received.UTC().Format(time.RFC3339Nano), "payload": payload, "order": order,
		}
		if adCharge != nil {
			msg["ad_charge"] = adCharge
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventPaymentsProviderEvent, id, id, msg)
	})
}

// ── commerce's decisions (payments.outcome) ─────────────────────────────

type outcomeMsg struct {
	OutcomeID       string                  `json:"outcome_id"`
	Kind            string                  `json:"kind"`
	RequestID       *string                 `json:"request_id"`
	DesignerID      *string                 `json:"designer_id"`
	AttemptID       *string                 `json:"attempt_id"`
	ProviderEventID *string                 `json:"provider_event_id"`
	Reference       *string                 `json:"reference"`
	ProviderRef     *string                 `json:"provider_ref"`
	Amount          *money                  `json:"amount"`
	Fee             *money                  `json:"fee"`
	Ledger          []repository.LedgerLine `json:"ledger"`
	Recipient       *struct {
		RecipientCode string `json:"recipient_code"`
		AccountName   string `json:"account_name"`
		BankName      string `json:"bank_name"`
		Last4         string `json:"last4"`
	} `json:"recipient"`
	Reason *string `json:"reason"`
	// TransferStatus is on payout_released: Paystack's status for the transfer. Only success (or none, from a
	// provider whose transfer is final when made, or a commerce older than this field) is paid.
	TransferStatus *string `json:"transfer_status"`
	// The ad_* kinds name a campaign and carry the amount in its currency.
	CampaignID *string `json:"campaign_id"`
	AdAmount   *money  `json:"ad_amount"`
	// TransitionID is the order transition a payout or refund answers.
	TransitionID *string `json:"transition_id"`
	// Partial marks a refund_issued of a dispute settled in part.
	Partial bool `json:"partial"`
	// AdVat is the VAT inside an ad charge or refund (C67), apart from AdAmount.
	AdVat *money `json:"ad_vat"`
	// PaidAt is on charge_settled: when the provider says it was paid. Kept as text, so one that can't be read never holds up the payment.
	PaidAt *string `json:"paid_at"`
}

// OnPaymentOutcome stores a money decision as made (S-6), once.
func (s *Services) OnPaymentOutcome(ctx context.Context, raw json.RawMessage) error {
	var m outcomeMsg
	if err := json.Unmarshal(raw, &m); err != nil {
		return err
	}
	var confirmedAfter time.Duration
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		// A reconcile request is answered with one mismatch per item.
		if m.Kind != "mismatch" {
			first, err := s.firstOutcome(ctx, tx, m)
			if err != nil {
				return err
			}
			if !first {
				// Money that moved on a redelivery, after a first answer that it had not, is booked all the same.
				failedKind := failureOf(m.Kind)
				if failedKind == "" {
					return nil
				}
				if news, err := repository.MovedAfterFailure(ctx, tx, m.Kind, failedKind, m.TransitionID, m.CampaignID, m.Reference, m.ProviderRef); err != nil || !news {
					return err
				}
			}
		}
		if strings.HasPrefix(m.Kind, "ad_") {
			return s.onAdOutcome(ctx, tx, m, raw)
		}
		if m.Kind == "charge_duplicate" {
			if m.ProviderEventID == nil || m.RequestID == nil || m.Reference == nil || m.ProviderRef == nil || m.Amount == nil {
				return errors.New("incomplete duplicate charge acknowledgement")
			}
			acknowledged, err := repository.AcknowledgeDuplicateProviderEvent(ctx, tx, *m.ProviderEventID, *m.RequestID,
				*m.Reference, *m.ProviderRef, m.Amount.Amount, m.Amount.Currency)
			if err != nil {
				return err
			}
			if !acknowledged {
				return errors.New("duplicate charge acknowledgement did not match the stored payment")
			}
			return nil
		}
		if m.Kind == "refund_issued" && m.RequestID != nil {
			// Two requests that found one refund at the provider: it is booked once, also when both arrive together.
			if _, err := repository.LockOrder(ctx, tx, *m.RequestID); err != nil {
				return err
			}
			if booked, err := repository.RefundBooked(ctx, tx, m.OutcomeID, m.ProviderRef); err != nil || booked {
				return err
			}
		}
		fresh, err := repository.RecordOutcome(ctx, tx, m.OutcomeID, m.Kind, m.RequestID, m.DesignerID, m.Reason, raw)
		if err != nil {
			return err
		}
		if m.ProviderEventID != nil {
			if err := repository.MarkProviderEvent(ctx, tx, *m.ProviderEventID, m.Kind); err != nil {
				return err
			}
		}
		if !fresh {
			return nil
		}
		switch m.Kind {
		case "recipient_verified", "recipient_failed":
			return s.storeRecipient(ctx, tx, m)
		case "mismatch", "charge_rejected", "payout_failed", "refund_failed":
			if m.Kind == "payout_failed" && m.RequestID != nil && deref(m.Reason) == repository.ReasonBalanceInsufficient {
				// The card money is not available at Stripe yet and the sweep asks again: a human is told once, if it lasts.
				young, told, err := repository.PayoutWait(ctx, tx, *m.RequestID, m.OutcomeID, PayoutPendingAfter)
				if err != nil {
					return err
				}
				if young || told {
					slog.Warn("payout waits for available balance", "step", "payments.outcome", "request_id", *m.RequestID, "outcome_id", m.OutcomeID)
					if err := repository.CloseOutcome(ctx, tx, m.OutcomeID); err != nil || !told {
						return err
					}
					// The open item may be about an unclear answer; this one says no money left, so staff may resend it.
					o, err := repository.GetOrder(ctx, tx, *m.RequestID)
					if err != nil {
						return err
					}
					_, err = repository.FailPayoutFromEvent(ctx, tx, o.ID, o.Designer.ID, o.Currency, *m.Reason, m.Reference, m.ProviderRef)
					return err
				}
			}
			// A human resolves these (§6.4); commerce never fixes the ledger.
			slog.Error("money needs attention", "step", "payments.outcome", "kind", m.Kind, "outcome_id", m.OutcomeID,
				"request_id", deref(m.RequestID), "reason", deref(m.Reason))
			if m.Kind == "mismatch" && deref(m.Reason) == "transfer_failed" && m.RequestID != nil {
				// Reconciliation found the transfer dead at the provider (failed, reversed, abandoned): the
				// payout fails as the transfer.failed webhook leaves it, so it never reads Processing for ever.
				_, err := repository.FailPayout(ctx, tx, *m.RequestID, m.Reference)
				return err
			}
			if m.Kind == "payout_failed" && m.RequestID != nil {
				o, err := repository.GetOrder(ctx, tx, *m.RequestID)
				if err != nil {
					return err
				}
				// A result for another attempt, or for a payout the provider confirmed, changes nothing.
				// A transfer.failed or transfer.reversed webhook says no money left; a refusal says so by its reason;
				// anything else (a timeout, a provider error) may have gone out and is kept as it was said.
				failure := deref(m.Reason)
				if m.ProviderEventID != nil {
					failure = "transfer_failed"
				}
				changed, err := repository.FailPayoutFromEvent(ctx, tx, o.ID, o.Designer.ID, o.Currency, failure, m.Reference, m.ProviderRef)
				if err != nil {
					return err
				}
				if !changed {
					// Already failed (a redelivery) still follows the rejection below; a confirmed payout or another
					// attempt's result is left alone entirely.
					state, err := repository.PayoutState(ctx, tx, o.ID)
					if err != nil {
						return err
					}
					changed = state == "failed"
				}
				if changed && deref(m.Reason) == reasonAccountInvalid {
					return s.lapsePayoutAccount(ctx, tx, o, m.OutcomeID)
				}
			}
			return nil
		}
		if m.Kind == "payout_confirmed" {
			return s.confirmPayout(ctx, tx, m)
		}
		if m.RequestID == nil || m.Amount == nil {
			return nil
		}
		o, err := repository.LockOrder(ctx, tx, *m.RequestID)
		if err != nil {
			return err
		}
		if m.Kind == "charge_settled" {
			return s.settleCharge(ctx, tx, o, m, &confirmedAfter)
		}
		if m.Kind == "payout_released" && (o.Payment == nil || o.Payment.State != "held") {
			// A payout is released from a held payment only. A second payout_released for the same order (two asks
			// for one payout, each answered under its own outcome id; Paystack paid once by the shared transfer
			// reference) must not book the escrow out again or tell the designer twice: keep it for a person.
			slog.ErrorContext(ctx, "money needs attention", "step", "outcome", "kind", m.Kind, "request_id", o.ID,
				"outcome_id", m.OutcomeID, "reason", "payout_released_when_not_held")
			return repository.FlagOutcomeAs(ctx, tx, m.OutcomeID, "not_applied", "payout_released_when_not_held")
		}
		if err := repository.AppendLedger(ctx, tx, m.OutcomeID, o.ID, m.Amount.Currency, m.Ledger); err != nil {
			return err
		}
		if failedKind := failureOf(m.Kind); failedKind != "" {
			if err := repository.CloseFailuresNowPaid(ctx, tx, failedKind, &o.ID, nil, nil); err != nil {
				return err
			}
		}
		switch m.Kind {
		case "payout_released":
			var fee *int64
			if m.Fee != nil {
				fee = &m.Fee.Amount
			}
			if err := repository.SetPaymentState(ctx, tx, o.ID, "released", fee, nil); err != nil {
				return err
			}
			if status := deref(m.TransferStatus); status != "" && status != "success" {
				// Paystack took the transfer but has not finished it: the ledger has moved, the payout is not paid yet.
				return s.payoutInFlight(ctx, tx, o, m, status)
			}
			if err := repository.UpsertPaidPayout(ctx, tx, o.ID, o.Designer.ID, m.Amount.Currency, m.Amount.Amount, m.ProviderRef, m.Reference); err != nil {
				return err
			}
			return notify(ctx, tx, note{To: o.DesignerAccountID, Kind: "payout", PayloadRef: o.ID, RefKind: "request",
				Msg: say("n.payout_released", "order", o.OrderNumber), Money: m.Amount, Email: true})
		case "refund_issued":
			if m.Partial {
				// The order is still released: only what went back is recorded.
				if err := repository.AddPaymentRefund(ctx, tx, o.ID, m.Amount.Amount); err != nil {
					return err
				}
				msg, err := s.refundNote(ctx, tx, o, say("n.order_part_refunded", "order", o.OrderNumber))
				if err != nil {
					return err
				}
				return notify(ctx, tx, note{To: o.CustomerAccountID, Kind: "status_change", PayloadRef: o.ID, RefKind: "request",
					Msg: msg, Money: m.Amount, Email: true})
			}
			if err := repository.SetPaymentState(ctx, tx, o.ID, "refunded", nil, nil); err != nil {
				return err
			}
			msg, err := s.refundNote(ctx, tx, o, say("n.order_refunded", "order", o.OrderNumber))
			if err != nil {
				return err
			}
			return notify(ctx, tx, note{To: o.CustomerAccountID, Kind: "status_change", PayloadRef: o.ID, RefKind: "request",
				Msg: msg, Money: m.Amount, Email: true})
		}
		return nil
	})
	if err == nil && confirmedAfter > 0 {
		// Only a charge that was booked counts, once the transaction committed (SLO of #413).
		metrics.Observe(metrics.PaymentTimeToConfirm, confirmedAfter.Seconds(), "outcome:held")
	}
	return err
}

// settleCharge books escrow for the first charge of an order that is still
// payable. Any other charge is money escrow must not hold: it is flagged
// for a human to refund, and nothing is booked.
func (s *Services) settleCharge(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, m outcomeMsg, confirmedAfter *time.Duration) error {
	if o.Status != "quoted" {
		return refundNeeded(ctx, tx, o, m, "order_not_payable")
	}
	if m.Reference == nil || o.Reference == nil || *m.Reference != *o.Reference {
		return refundNeeded(ctx, tx, o, m, "stale_checkout_reference")
	}
	if reason, err := s.checkoutDrift(ctx, tx, o, m); err != nil {
		return err
	} else if reason != "" {
		return refundNeeded(ctx, tx, o, m, reason)
	}
	var fee *int64
	if m.Fee != nil {
		fee = &m.Fee.Amount
	}
	settled, err := repository.SettlePayment(ctx, tx, o.ID, m.Reference, fee, m.ProviderRef, providerPaidAt(ctx, m.PaidAt, s.now()))
	if err != nil {
		return err
	}
	if !settled {
		return refundNeeded(ctx, tx, o, m, "duplicate_charge")
	}
	if err := repository.AppendLedger(ctx, tx, m.OutcomeID, o.ID, m.Amount.Currency, m.Ledger); err != nil {
		return err
	}
	// The seconds from the checkout starting to the webhook confirming it.
	// An order with no recorded attempt (older data) is booked without a measurement.
	if started, err := repository.PaymentAttemptStartedAt(ctx, tx, *m.Reference); err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return err
	} else if d := s.now().Sub(started); err == nil && d > 0 {
		*confirmedAfter = d
	}
	provider := "paystack"
	if o.Payment != nil && o.Payment.Provider != "" {
		provider = o.Payment.Provider
	}
	o.Payment = &model.Payment{Provider: provider, State: "held", AmountCents: m.Amount.Amount, Currency: m.Amount.Currency}
	o.ProviderRef = m.ProviderRef
	if m.Reference != nil {
		o.Reference = m.Reference
	}
	if err := s.move(ctx, tx, o, "paid", "customer", repository.OrderChange{}); err != nil {
		return err
	}
	if err := notify(ctx, tx, note{To: o.CustomerAccountID, Kind: "status_change", PayloadRef: o.ID, RefKind: "request",
		Msg: say("n.payment_received", "order", o.OrderNumber), Money: m.Amount, Email: true}); err != nil {
		return err
	}
	return notify(ctx, tx, note{To: o.DesignerAccountID, Kind: "status_change", PayloadRef: o.ID, RefKind: "request",
		Msg: say("n.order_funded", "order", o.OrderNumber), Money: m.Amount, Email: true})
}

func refundNeeded(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, m outcomeMsg, reason string) error {
	slog.Error("charge settled that escrow must not hold; refund needed", "step", "payments.outcome",
		"request_id", o.ID, "status", o.Status, "outcome_id", m.OutcomeID, "reason", reason)
	return repository.FlagOutcome(ctx, tx, m.OutcomeID, "refund_needed", reason)
}

// firstResult claims the request_id of the result being handled; false
// means an earlier result for the same request won (shared-messaging.md
// rule 9).
func (s *Services) firstResult(ctx context.Context, tx pgx.Tx, event string) (bool, error) {
	id := kafka.RequestID(ctx)
	if id == "" {
		return true, nil
	}
	return repository.ClaimResult(ctx, tx, id, event)
}

// firstOutcome claims one payment decision. Commerce answers one request with
// several decisions (a dispute settled in part: a refund, then the payout; an
// ad refund across charges: one per charge), so the claim is per decision
// slot within the request. The first decision in a slot wins, so a
// redelivered request that commerce decides differently the second time (a
// payout_failed after a pending payout_released) is still dropped. The one
// exception is OnPaymentOutcome's: a failure that a redelivery reverses
// (refund_failed, then refund_issued) is booked, since that money moved.
func (s *Services) firstOutcome(ctx context.Context, tx pgx.Tx, m outcomeMsg) (bool, error) {
	id := kafka.RequestID(ctx)
	if id == "" {
		return true, nil
	}
	return repository.ClaimResult(ctx, tx, id+"/"+outcomeSlot(m), kafka.EventPaymentsOutcome)
}

// failureOf names the failure a payment that went through answers, empty for any other outcome.
func failureOf(kind string) string {
	switch kind {
	case "payout_released":
		return "payout_failed"
	case "refund_issued":
		return "refund_failed"
	case "ad_refund_issued":
		return "ad_refund_failed"
	}
	return ""
}

// outcomeSlot names the decision an outcome is: kinds that answer the same
// question share a slot (settled, rejected or duplicate are one charge
// decision); an ad outcome is per charge reference.
func outcomeSlot(m outcomeMsg) string {
	kind := m.Kind
	if strings.HasPrefix(kind, "ad_") {
		ref := ""
		if m.Reference != nil {
			ref = *m.Reference
		}
		return "ad:" + ref
	}
	if i := strings.IndexByte(kind, '_'); i > 0 {
		return kind[:i] // charge, payout, refund, recipient
	}
	return kind
}

// OnPaymentOutcomeFailed keeps a decision common could not apply after
// retries, flagged for a human (§6.4).
func (s *Services) OnPaymentOutcomeFailed(ctx context.Context, raw json.RawMessage, cause error) error {
	var m outcomeMsg
	if err := json.Unmarshal(raw, &m); err != nil {
		return err
	}
	slog.Error("money needs attention", "step", "payments.outcome", "kind", m.Kind, "outcome_id", m.OutcomeID,
		"request_id", deref(m.RequestID), "reason", "not_applied", "error", cause)
	if m.Kind == "charge_duplicate" {
		// Acknowledgements are not payment outcomes. Keep the provider event
		// unprocessed for operational recovery, without inventing an outcome row.
		return nil
	}
	if strings.HasPrefix(m.Kind, "ad_") && m.CampaignID != nil {
		return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return repository.RecordUnappliedAdOutcome(ctx, tx, m.OutcomeID, m.Kind, *m.CampaignID, m.Reason, raw)
		})
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.RecordUnappliedOutcome(ctx, tx, m.OutcomeID, m.Kind, m.RequestID, m.DesignerID, m.Reason, raw)
	})
}

func (s *Services) storeRecipient(ctx context.Context, tx pgx.Tx, m outcomeMsg) error {
	if m.DesignerID == nil || m.AttemptID == nil {
		return nil
	}
	verified := m.Kind == "recipient_verified"
	var code, name, bank, last4 *string
	if m.Recipient != nil {
		code, name, bank, last4 = &m.Recipient.RecipientCode, &m.Recipient.AccountName, &m.Recipient.BankName, &m.Recipient.Last4
	}
	if err := s.allowReviewPayouts(ctx, tx); err != nil {
		return err
	}
	applied, err := repository.FinishPayoutAttempt(ctx, tx, *m.DesignerID, *m.AttemptID, verified, code, name, bank, last4, m.Reason)
	if err != nil || !applied || !verified {
		return err
	}
	return s.releaseQueuedPayouts(ctx, tx, *m.DesignerID)
}

// reasonTransferNeedsCode is commerce's reason (transfer_otp_required) for a transfer that waits for a code no one enters.
const reasonTransferNeedsCode = "transfer_otp_required"

// payoutInFlight records a payout whose transfer is not final: pending, not paid. A transfer waiting for an OTP
// never finishes without a person, so it is raised at once as money that needs attention.
func (s *Services) payoutInFlight(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, m outcomeMsg, status string) error {
	if err := repository.UpsertPendingPayout(ctx, tx, o.ID, o.Designer.ID, m.Amount.Currency, status, m.Amount.Amount, m.ProviderRef, m.Reference); err != nil {
		return err
	}
	if status != "otp" {
		return nil // the transfer.success event pays it; a sweep flags one that never finishes
	}
	slog.Error("money needs attention", "step", "payments.outcome", "kind", m.Kind, "outcome_id", m.OutcomeID,
		"request_id", o.ID, "reason", reasonTransferNeedsCode, "transfer_status", status)
	return repository.FlagOutcomeAs(ctx, tx, m.OutcomeID, "transfer_pending", reasonTransferNeedsCode)
}

// confirmPayout is Paystack's transfer.success: the pending payout is paid, and the designer hears of it now.
func (s *Services) confirmPayout(ctx context.Context, tx pgx.Tx, m outcomeMsg) error {
	if m.RequestID == nil {
		return nil
	}
	o, err := repository.LockOrder(ctx, tx, *m.RequestID)
	if err != nil {
		return err
	}
	amount, currency, ok, err := repository.ConfirmPayout(ctx, tx, o.ID, m.Reference, m.ProviderRef)
	if err != nil {
		return err
	}
	if !ok {
		state, err := repository.PayoutState(ctx, tx, o.ID)
		if err != nil {
			return err
		}
		if state == "" {
			// The send outcome has not landed yet: fail so the message comes back after it.
			return errors.New("transfer confirmed before the payout was recorded")
		}
		if state != "paid" {
			slog.Warn("transfer.success for a payout that is not pending", "step", "payments.outcome", "request_id", o.ID, "state", state)
		}
		return nil
	}
	if err := repository.CloseTransferFlag(ctx, tx, o.ID, "transfer finished at the provider"); err != nil {
		return err
	}
	return notify(ctx, tx, note{To: o.DesignerAccountID, Kind: "payout", PayloadRef: o.ID, RefKind: "request",
		Msg: say("n.payout_released", "order", o.OrderNumber), Money: &money{Amount: amount, Currency: currency}, Email: true})
}

// reasonAccountInvalid is commerce's reason for a payout the provider refused
// because it no longer accepts the account.
const reasonAccountInvalid = "account_invalid"

// payoutQueued says a delivered order's payout waits: the designer's payout
// account lapsed or is being verified again (flows/designer.md §1).
func payoutQueued(o *repository.OrderRow) bool {
	return o.DesignerKYC == "lapsed" || o.DesignerKYC == "pending"
}

// lapsePayoutAccount marks the designer's verified payout account lapsed after
// the provider rejected it, and tells them; their posts stop taking requests
// and delivered orders wait until the account is verified again.
func (s *Services) lapsePayoutAccount(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, outcomeID string) error {
	lapsed, err := repository.LapseKYC(ctx, tx, o.Designer.ID, reasonAccountInvalid)
	if err != nil {
		return err
	}
	if !lapsed && !payoutQueued(o) {
		return nil // the account was not verified: a human reads the failure
	}
	// The payout waits in the queue, which sends it once the account is verified.
	if err := repository.QueuePayout(ctx, tx, o.ID); err != nil {
		return err
	}
	if err := repository.CloseOutcome(ctx, tx, outcomeID); err != nil || !lapsed {
		return err
	}
	return notify(ctx, tx, note{To: o.DesignerAccountID, Kind: "payout", PayloadRef: o.ID, RefKind: "request",
		Msg: say("n.payout_rejected"), Email: true})
}

// releaseQueuedPayouts sends the payouts that waited for the designer's
// account to be verified again.
func (s *Services) releaseQueuedPayouts(ctx context.Context, tx pgx.Tx, designerID string) error {
	queued, err := repository.QueuedPayouts(ctx, tx, designerID, PayoutRetryAfter, PayoutRetries)
	if err != nil {
		return err
	}
	for _, id := range queued {
		if err := s.RetryPayout(ctx, tx, id); err != nil {
			return err
		}
	}
	return nil
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

// Disputes is support's list of orders under dispute (order-lifecycle.md §2).
func (s *Services) Disputes(ctx context.Context, p *Principal, pg Paging) (any, error) {
	if !p.IsStaff {
		return nil, newErr(http.StatusForbidden, "forbidden", "Dispute resolution is staff-only")
	}
	var list []model.StaffDispute
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if list, err = repository.DisputedOrders(ctx, tx, pg.Offset, pg.Limit+1); err != nil {
			return err
		}
		ids := make([]string, len(list))
		for i, d := range list {
			ids[i] = d.OrderID
		}
		return repository.RecordStaffListed(ctx, tx, p.AccountID, ids)
	})
	for i := range list {
		if list[i].PostThumbKey != nil {
			url := s.mediaURL(ctx)(*list[i].PostThumbKey)
			list[i].PostThumbURL = &url
		}
	}
	return page(list, pg), err
}

// lookName is the short name a notification gives a look: the caption up to
// its first dash, line break, comma or full stop, kept to 48 characters.
func lookName(caption string) string {
	name := strings.TrimSpace(caption)
	for _, cut := range []string{" — ", "\n", ", ", ". "} {
		name, _, _ = strings.Cut(name, cut)
	}
	name = strings.TrimSpace(name)
	const limit = 48
	if utf8.RuneCountInString(name) <= limit {
		return name
	}
	cut := []rune(name)[:limit]
	if i := strings.LastIndex(string(cut), " "); i > limit/2 {
		return string(cut)[:i] + "…"
	}
	return strings.TrimSpace(string(cut)) + "…"
}
