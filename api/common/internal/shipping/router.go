package shipping

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"sync"
)

// rateTag joins an adapter's name to the id of a rate it quoted, so a chosen
// rate carries the adapter that must buy it.
const rateTag = "~"

// Router fronts the adapters a deployment runs. A quote asks every adapter
// that covers the route and merges the rates, each tagged with its adapter;
// a label, tracking and a webhook go to the adapter that issued the shipment.
type Router struct {
	names    []string
	by       map[string]Carrier
	origins  map[string]map[string]bool
	fallback string
}

// NewRouter puts adapters behind one Carrier. origins limits an adapter to the
// origin countries listed for it; an adapter with no list is asked about every one.
func NewRouter(origins map[string][]string, adapters ...Carrier) (*Router, error) {
	r := &Router{by: map[string]Carrier{}, origins: map[string]map[string]bool{}}
	for _, a := range adapters {
		n := a.Name()
		if n == "" || strings.Contains(n, rateTag) || strings.Contains(n, ",") {
			return nil, fmt.Errorf("shipping: %q is not a usable adapter name", n)
		}
		if _, dup := r.by[n]; dup {
			return nil, fmt.Errorf("shipping: carrier %q named twice", n)
		}
		r.names = append(r.names, n)
		r.by[n] = a
		if list := origins[n]; len(list) > 0 {
			set := map[string]bool{}
			for _, c := range list {
				set[strings.ToUpper(strings.TrimSpace(c))] = true
			}
			r.origins[n] = set
		}
	}
	if len(r.names) == 0 {
		return nil, errors.New("shipping: no carrier to route to")
	}
	r.fallback = r.names[0]
	return r, nil
}

// Name lists the adapters the router fronts.
func (r *Router) Name() string { return strings.Join(r.names, ",") }

// Adapters lists the adapter names, in the order they were named.
func (r *Router) Adapters() []string { return append([]string(nil), r.names...) }

// Unverified says whether any adapter has not met its live carrier.
func (r *Router) Unverified() bool {
	for _, a := range r.by {
		if u, ok := a.(Unverified); ok && u.Unverified() {
			return true
		}
	}
	return false
}

// UnverifiedNames lists the adapters that have not met their live carrier.
func (r *Router) UnverifiedNames() []string {
	var out []string
	for _, n := range r.names {
		if u, ok := r.by[n].(Unverified); ok && u.Unverified() {
			out = append(out, n)
		}
	}
	return out
}

// Covers says whether an adapter is asked about a route: its listed origins
// and its own knowledge both allow it.
func (r *Router) Covers(adapter, origin, destination string) bool {
	a, ok := r.by[adapter]
	if !ok {
		return false
	}
	if set := r.origins[adapter]; set != nil && !set[strings.ToUpper(origin)] {
		return false
	}
	if c, ok := a.(Coverer); ok {
		return c.Covers(origin, destination)
	}
	return true
}

// split reads which adapter a rate id belongs to and the id it quoted. An id
// with no tag is read as the only adapter's, as rates stored before the router were.
func (r *Router) split(id string) (adapter, rest string, ok bool) {
	if name, tail, found := strings.Cut(id, rateTag); found {
		if _, known := r.by[name]; known {
			return name, tail, true
		}
		return "", "", false
	}
	if len(r.names) == 1 {
		return r.names[0], id, true
	}
	return "", "", false
}

func (r *Router) Quote(ctx context.Context, q QuoteRequest) ([]Rate, error) {
	type answer struct {
		rates []Rate
		err   error
	}
	var asked []string
	for _, n := range r.names {
		if r.Covers(n, q.From.Country, q.To.Country) {
			asked = append(asked, n)
		}
	}
	if len(asked) == 0 {
		return nil, ErrNoRates
	}
	answers := make([]answer, len(asked))
	var wg sync.WaitGroup
	for i, n := range asked {
		wg.Add(1)
		go func() {
			defer wg.Done()
			answers[i].rates, answers[i].err = r.by[n].Quote(ctx, q)
		}()
	}
	wg.Wait()
	var out []Rate
	var failure error
	for i, a := range answers {
		if a.err != nil {
			if !errors.Is(a.err, ErrNoRates) {
				slog.WarnContext(ctx, "carrier quote failed", "step", "shipping.quote", "carrier", asked[i], "error", a.err)
				if failure == nil {
					failure = a.err
				}
			}
			continue
		}
		for _, rt := range a.rates {
			rt.ID = asked[i] + rateTag + rt.ID
			out = append(out, rt)
		}
	}
	if len(out) > 0 {
		return out, nil
	}
	if failure != nil {
		return nil, failure
	}
	return nil, ErrNoRates
}

func (r *Router) BuyLabel(ctx context.Context, l LabelRequest) (Label, error) {
	adapter, id, ok := r.split(l.Rate.ID)
	if !ok {
		return Label{}, fmt.Errorf("%w: no carrier issued rate %q", ErrUnavailable, l.Rate.ID)
	}
	l.Rate.ID = id
	label, err := r.by[adapter].BuyLabel(ctx, l)
	if err != nil {
		return Label{}, err
	}
	label.Adapter = adapter
	if label.Carrier == "" {
		label.Carrier = adapter
	}
	return label, nil
}

// FindLabel asks the adapter that issued the rate whether it bought the label.
func (r *Router) FindLabel(ctx context.Context, l LabelRequest) (*Label, error) {
	adapter, id, ok := r.split(l.Rate.ID)
	if !ok {
		return nil, fmt.Errorf("%w: no carrier issued rate %q", ErrUnavailable, l.Rate.ID)
	}
	l.Rate.ID = id
	label, err := FindLabelWith(ctx, r.by[adapter], l)
	if err != nil || label == nil {
		return nil, err
	}
	label.Adapter = adapter
	if label.Carrier == "" {
		label.Carrier = adapter
	}
	return label, nil
}

// AdapterOf names the adapter a rate id belongs to.
func (r *Router) AdapterOf(rateID string) (string, bool) {
	adapter, _, ok := r.split(rateID)
	return adapter, ok
}

// Track reads through the first adapter; use TrackVia where the adapter is known.
func (r *Router) Track(ctx context.Context, tracking, carrierRef string) ([]Event, error) {
	return r.TrackVia(ctx, "", tracking, carrierRef)
}

func (r *Router) TrackVia(ctx context.Context, adapter, tracking, carrierRef string) ([]Event, error) {
	a, ok := r.pick(adapter)
	if !ok {
		return nil, fmt.Errorf("%w: carrier %q is not running", ErrUnavailable, adapter)
	}
	return a.Track(ctx, tracking, carrierRef)
}

// pick is the named adapter; "" is the first one.
func (r *Router) pick(name string) (Carrier, bool) {
	if name == "" {
		name = r.fallback
	}
	a, ok := r.by[name]
	return a, ok
}

func (r *Router) ParseWebhook(body []byte, signature string) (string, []Event, error) {
	a, _ := r.pick("")
	return a.ParseWebhook(body, signature)
}

func (r *Router) WebhookVia(adapter string, body []byte, h http.Header) (string, []Event, error) {
	a, ok := r.pick(adapter)
	if !ok {
		return "", nil, ErrBadSignature
	}
	return a.ParseWebhook(body, signatureOf(a, h))
}
